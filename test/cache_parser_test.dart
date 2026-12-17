import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/utils/cache_parser.dart';

void main() {
  group('CacheParser - encodeCachedHistory & parseCachedHistory', () {
    test('Gidiş-dönüş testi (round-trip): rawGuc, zaman damgası ve tüm alanlar korunur', () {
      final sampleTime1 = DateTime(2026, 6, 15, 14, 30, 45);
      final sampleTime2 = DateTime(2026, 6, 15, 14, 40, 0);

      final originalList = [
        SolarData(
          time: sampleTime1,
          ortamSicaklik: 28.5,
          ortamNem: 42.0,
          panelSicaklik: 45.8,
          akim: 6.25,
          gerilim: 240.0,
          isinim: 820.5,
          rawGuc: 1500.0,
        ),
        SolarData(
          time: sampleTime2,
          ortamSicaklik: 29.0,
          ortamNem: 40.0,
          panelSicaklik: 46.2,
          akim: 5.0,
          gerilim: 220.0,
          isinim: 700.0,
          rawGuc: null, // rawGuc null iken güç akim*gerilim olmalı
        ),
      ];

      final encoded = encodeCachedHistory(originalList);
      expect(encoded, isA<String>());
      expect(encoded.isNotEmpty, isTrue);

      final parsed = parseCachedHistory(encoded);
      expect(parsed.length, equals(2));

      // Kayıt 1 doğrulaması (rawGuc mevcut)
      expect(parsed[0].time.millisecondsSinceEpoch, equals(sampleTime1.millisecondsSinceEpoch));
      expect(parsed[0].ortamSicaklik, equals(28.5));
      expect(parsed[0].ortamNem, equals(42.0));
      expect(parsed[0].panelSicaklik, equals(45.8));
      expect(parsed[0].akim, equals(6.25));
      expect(parsed[0].gerilim, equals(240.0));
      expect(parsed[0].isinim, equals(820.5));
      expect(parsed[0].rawGuc, equals(1500.0));
      expect(parsed[0].guc, equals(1500.0));

      // Kayıt 2 doğrulaması (rawGuc null, dinamik guc hesaplaması)
      expect(parsed[1].time.millisecondsSinceEpoch, equals(sampleTime2.millisecondsSinceEpoch));
      expect(parsed[1].ortamSicaklik, equals(29.0));
      expect(parsed[1].ortamNem, equals(40.0));
      expect(parsed[1].panelSicaklik, equals(46.2));
      expect(parsed[1].akim, equals(5.0));
      expect(parsed[1].gerilim, equals(220.0));
      expect(parsed[1].isinim, equals(700.0));
      expect(parsed[1].rawGuc, isNull);
      expect(parsed[1].guc, equals(1100.0)); // 5.0 * 220.0
    });

    test('Null giriş: boş liste döner, çökme olmaz', () {
      final result = parseCachedHistory(null);
      expect(result, isEmpty);
    });

    test('Boş string ve sadece boşluk içeren giriş: boş liste döner', () {
      expect(parseCachedHistory(''), isEmpty);
      expect(parseCachedHistory('   \n\t  '), isEmpty);
    });

    test('Boş JSON listesi ("[]"): boş liste döner', () {
      expect(parseCachedHistory('[]'), isEmpty);
    });

    test('Bozuk JSON: çökme olmadan yakalanır, hata günlüğe yazılır ve boş liste döner', () {
      expect(parseCachedHistory('{invalid json...'), isEmpty);
      expect(parseCachedHistory('{"not": "a list"}'), isEmpty);
      expect(parseCachedHistory('<xml>not json</xml>'), isEmpty);
    });

    test('Eksik alanlı kayıt: çökmeksizin okunur; eksik sensör null, akım/gerilim 0.0 olur', () {
      final partialJson = jsonEncode([
        {'zaman_damgasi': 1718451045000}
      ]);
      final result = parseCachedHistory(partialJson);
      expect(result.length, equals(1));
      expect(result[0].time.millisecondsSinceEpoch, equals(1718451045000));
      expect(result[0].ortamSicaklik, isNull);
      expect(result[0].ortamNem, isNull);
      expect(result[0].panelSicaklik, isNull);
      expect(result[0].akim, equals(0.0));
      expect(result[0].gerilim, equals(0.0));
      expect(result[0].isinim, isNull);
      // Önbelleğe yazılıp okununca da eksik kalır
      expect(parseCachedHistory(encodeCachedHistory(result)).single.isinim, isNull);
      expect(result[0].rawGuc, isNull);
    });

    test('Eski şemalı kayıt (guc, isima, string formatlı sayılar): başarıyla ayrıştırılır', () {
      final legacyJson = jsonEncode([
        {
          'zaman_damgasi': 1718451045000,
          'guc': 1350.0,
          'isima': 780.0,
          'ortam_sicaklik': '26,5',
          'akim': '5.5',
          'gerilim': 230,
        }
      ]);
      final result = parseCachedHistory(legacyJson);
      expect(result.length, equals(1));
      expect(result[0].rawGuc, equals(1350.0));
      expect(result[0].isinim, equals(780.0));
      expect(result[0].ortamSicaklik, equals(26.5));
      expect(result[0].akim, equals(5.5));
      expect(result[0].gerilim, equals(230.0));
    });

    test('FIX A gereği zaman damgasız kayıt atlanır (DateTime.now() atanıp isDataStale yanıltılmaz)', () {
      final mixedJson = jsonEncode([
        {
          // zaman damgası YOK
          'ortam_sicaklik': 30.0,
          'akim': 4.0,
        },
        {
          // zaman damgası null
          'zaman_damgasi': null,
          'ortam_sicaklik': 31.0,
        },
        {
          // geçerli zaman damgası
          'zaman_damgasi': 1718451045000,
          'ortam_sicaklik': 25.0,
        },
      ]);

      final result = parseCachedHistory(mixedJson);
      // İlk 2 zaman damgasız kayıt atlanmalı, yalnızca 3. kayıt gelmeli
      expect(result.length, equals(1));
      expect(result[0].time.millisecondsSinceEpoch, equals(1718451045000));
      expect(result[0].ortamSicaklik, equals(25.0));
    });

    test('Liste içinde Map olmayan veya geçersiz elemanlar güvenle atlanır', () {
      final invalidItemsJson = jsonEncode([
        123,
        'string element',
        null,
        {'zaman_damgasi': 1718451045000, 'ortam_sicaklik': 24.0}
      ]);

      final result = parseCachedHistory(invalidItemsJson);
      expect(result.length, equals(1));
      expect(result[0].time.millisecondsSinceEpoch, equals(1718451045000));
    });

    test('encodeCachedHistory null elemanları eler ve boş listede "[]" döndürür', () {
      expect(encodeCachedHistory([]), equals('[]'));
      expect(encodeCachedHistory([null, null]), equals('[]'));

      final listWithNulls = [
        null,
        SolarData(
          time: DateTime(2026, 6, 15, 12, 0),
          ortamSicaklik: 25.0,
          ortamNem: 50.0,
          panelSicaklik: 35.0,
          akim: 5.0,
          gerilim: 220.0,
          isinim: 600.0,
        ),
        null,
      ];
      final encoded = encodeCachedHistory(listWithNulls);
      final decoded = jsonDecode(encoded) as List;
      expect(decoded.length, equals(1));
    });

    test('SharedPreferences cache temizleme sonrası parseCachedHistory boş döner', () async {
      SharedPreferences.setMockInitialValues({
        'cached_history': jsonEncode([
          {'zaman_damgasi': 1718451045000, 'ortam_sicaklik': 25.0}
        ]),
        'cached_enerji': 12.5,
        'cached_history_interval_15.06.2026': '[]',
        'cached_notifications': '[]',
        'cached_db_notifications': '[]',
      });

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cached_history'), isNotNull);

      // _clearCache işlemi simülasyonu
      await prefs.remove('cached_history');
      await prefs.remove('cached_enerji');
      for (final key in prefs.getKeys()) {
        if (key.startsWith('cached_history_interval_')) {
          await prefs.remove(key);
        }
      }
      await prefs.remove('cached_notifications');
      await prefs.remove('cached_db_notifications');

      // Temizleme sonrası okuma
      final afterClear = prefs.getString('cached_history');
      final parsed = parseCachedHistory(afterClear);
      expect(parsed, isEmpty);
      expect(prefs.getDouble('cached_enerji'), isNull);
      expect(prefs.getString('cached_notifications'), isNull);
      expect(prefs.getString('cached_db_notifications'), isNull);
    });
  });

  group('Cache Migration & Multi-Panel Cache Tests (2c)', () {
    test('Eski anahtarlar -> legacy anahtarlara doğru taşınır', () async {
      SharedPreferences.setMockInitialValues({
        'cached_history': '[{"zaman_damgasi": 1718451045000, "ortam_sicaklik": 25.0}]',
        'cached_enerji': 14.8,
        'cached_enerji_saat': 1718450400000,
        'cached_notifications': '[{"id": "n1", "baslik": "Uyarı"}]',
        'cached_db_notifications': '[{"id": "n_old"}]',
        'last_sync_time': '2026-06-15 14:30',
        'cached_history_interval_15.06.2026': '[{"zaman_damgasi": 1718451045000}]',
        'chartConfigs': '[{"xParameter": "Zaman"}]',
        'isDarkMode': true,
        'notifyPowerDrop': false,
      });

      final prefs = await SharedPreferences.getInstance();
      await migrateCacheToV2(prefs);

      // Legacy önekli anahtarlara taşınmış olmalı
      expect(prefs.getString('cached_legacy_history'), equals('[{"zaman_damgasi": 1718451045000, "ortam_sicaklik": 25.0}]'));
      expect(prefs.getDouble('cached_legacy_enerji'), equals(14.8));
      expect(prefs.getInt('cached_legacy_enerji_saat'), equals(1718450400000));
      expect(prefs.getString('cached_legacy_notifications'), equals('[{"id": "n1", "baslik": "Uyarı"}]'));
      expect(prefs.getString('cached_legacy_last_sync_time'), equals('2026-06-15 14:30'));
      expect(prefs.getString('cached_legacy_history_interval_15.06.2026'), equals('[{"zaman_damgasi": 1718451045000}]'));
      expect(prefs.getBool('cache_migrated_v2'), isTrue);

      // Eski anahtarlar silinmiş olmalı
      expect(prefs.containsKey('cached_history'), isFalse);
      expect(prefs.containsKey('cached_enerji'), isFalse);
      expect(prefs.containsKey('cached_enerji_saat'), isFalse);
      expect(prefs.containsKey('cached_notifications'), isFalse);
      expect(prefs.containsKey('cached_db_notifications'), isFalse);
      expect(prefs.containsKey('last_sync_time'), isFalse);
      expect(prefs.containsKey('cached_history_interval_15.06.2026'), isFalse);

      // Ayarlar ve tema korunmalı
      expect(prefs.getString('chartConfigs'), equals('[{"xParameter": "Zaman"}]'));
      expect(prefs.getBool('isDarkMode'), isTrue);
      expect(prefs.getBool('notifyPowerDrop'), isFalse);
    });

    test('İkinci çalıştırma değişiklik yapmaz (idempotent)', () async {
      SharedPreferences.setMockInitialValues({
        'cached_legacy_history': '[{"zaman_damgasi": 1718451045000}]',
        'cache_migrated_v2': true,
      });

      final prefs = await SharedPreferences.getInstance();
      await migrateCacheToV2(prefs);

      expect(prefs.getString('cached_legacy_history'), equals('[{"zaman_damgasi": 1718451045000}]'));
      expect(prefs.getBool('cache_migrated_v2'), isTrue);
    });

    test('Boş SharedPreferences üzerinde migration güvenle tamamlanır ve bayrağı ayarlar', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await migrateCacheToV2(prefs);

      expect(prefs.getBool('cache_migrated_v2'), isTrue);
      expect(prefs.getString('cached_legacy_history'), isNull);
    });

    test('İki panelin önbelleği birbirine karışmaz', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString(PanelCacheKeys.history('panel_a'), '[{"id": "a"}]');
      await prefs.setString(PanelCacheKeys.history('panel_b'), '[{"id": "b"}]');
      await prefs.setDouble(PanelCacheKeys.enerji('panel_a'), 10.5);
      await prefs.setDouble(PanelCacheKeys.enerji('panel_b'), 20.5);

      expect(prefs.getString(PanelCacheKeys.history('panel_a')), equals('[{"id": "a"}]'));
      expect(prefs.getString(PanelCacheKeys.history('panel_b')), equals('[{"id": "b"}]'));
      expect(prefs.getDouble(PanelCacheKeys.enerji('panel_a')), equals(10.5));
      expect(prefs.getDouble(PanelCacheKeys.enerji('panel_b')), equals(20.5));
    });

    test('clearAllCachedData: cached_ ile başlayan tüm anahtarları ve last_sync_time siler; chartConfigs, tema ve notify* dokunulmaz', () async {
      SharedPreferences.setMockInitialValues({
        'cached_legacy_history': '[...]',
        'cached_panel_b_history': '[...]',
        'cached_legacy_enerji': 15.0,
        'cached_legacy_notifications': '[...]',
        'cached_legacy_history_interval_01.01.2026': '[...]',
        'last_sync_time': '2026-01-01',
        'cache_migrated_v2': true,
        'chartConfigs': 'charts_json',
        'historyChartConfigs': 'history_charts_json',
        'isDarkMode': true,
        'notifyPowerDrop': true,
        'notifyPanelKritik': false,
      });

      final prefs = await SharedPreferences.getInstance();
      await clearAllCachedData(prefs);

      // cached_ ile başlayanlar ve last_sync_time silindi
      expect(prefs.containsKey('cached_legacy_history'), isFalse);
      expect(prefs.containsKey('cached_panel_b_history'), isFalse);
      expect(prefs.containsKey('cached_legacy_enerji'), isFalse);
      expect(prefs.containsKey('cached_legacy_notifications'), isFalse);
      expect(prefs.containsKey('cached_legacy_history_interval_01.01.2026'), isFalse);
      expect(prefs.containsKey('last_sync_time'), isFalse);

      // Korunması gereken ayarlar
      expect(prefs.getBool('cache_migrated_v2'), isTrue);
      expect(prefs.getString('chartConfigs'), equals('charts_json'));
      expect(prefs.getString('historyChartConfigs'), equals('history_charts_json'));
      expect(prefs.getBool('isDarkMode'), isTrue);
      expect(prefs.getBool('notifyPowerDrop'), isTrue);
      expect(prefs.getBool('notifyPanelKritik'), isFalse);
    });
  });
}
