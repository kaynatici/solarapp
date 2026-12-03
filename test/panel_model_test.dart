import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/models/report_constants.dart';

void main() {
  group('Panel Model Tests', () {
    test('Panel.fromJson geçerli haritayı doğru ayrıştırır', () {
      final json = {
        'ad': 'Test Çatı Paneli',
        'enlem': 37.585,
        'boylam': 36.937,
        'birimFiyat': 2.85,
        'olcumAraligiDk': 10,
        'uyeUidler': ['uid_1', 'uid_2'],
        'olusturmaTarihi': 1715342400000,
        'eskiYol': true,
      };

      final panel = Panel.fromJson('legacy', json);

      expect(panel.id, equals('legacy'));
      expect(panel.ad, equals('Test Çatı Paneli'));
      expect(panel.enlem, equals(37.585));
      expect(panel.boylam, equals(36.937));
      expect(panel.birimFiyat, equals(2.85));
      expect(panel.olcumAraligiDk, equals(10));
      expect(panel.uyeUidler, containsAll(['uid_1', 'uid_2']));
      expect(panel.olusturmaTarihi, isNotNull);
      expect(panel.eskiYol, isTrue);
      expect(panel.isMember('uid_1'), isTrue);
      expect(panel.isMember('uid_other'), isFalse);
      expect(panel.isMember(null), isFalse);
    });

    test('Panel.toJson doğru Firestore alanlarını üretir', () {
      final panel = Panel(
        id: 'p_101',
        ad: 'Arazi Paneli',
        enlem: 37.6,
        boylam: 36.9,
        birimFiyat: 2.5,
        olcumAraligiDk: 15,
        uyeUidler: ['uid_abc'],
        olusturmaTarihi: DateTime.utc(2026, 5, 10, 12, 0, 0),
        eskiYol: false,
      );

      final json = panel.toJson();

      expect(json['ad'], equals('Arazi Paneli'));
      expect(json['enlem'], equals(37.6));
      expect(json['boylam'], equals(36.9));
      expect(json['birimFiyat'], equals(2.5));
      expect(json['olcumAraligiDk'], equals(15));
      expect(json['uyeUidler'], equals(['uid_abc']));
      expect(json['eskiYol'], isFalse);
      expect(json['olusturmaTarihi'], isNotNull);
    });

    test('Eksik ve null alanlarda güvenli varsayılanlar kullanılır', () {
      final panel = Panel.fromJson('p_default', {});

      expect(panel.id, equals('p_default'));
      expect(panel.ad, equals(''));
      expect(panel.enlem, equals(0.0));
      expect(panel.boylam, equals(0.0));
      expect(panel.birimFiyat, equals(0.0));
      expect(panel.olcumAraligiDk, equals(10));
      expect(panel.uyeUidler, isEmpty);
      expect(panel.olusturmaTarihi, isNull);
      expect(panel.eskiYol, isFalse);
    });

    test('toMapWithId önbellek için id ve epoch ms üretir', () {
      final panel = Panel(
        id: 'p_cache',
        ad: 'Çatı 2',
        enlem: 37.1,
        boylam: 36.2,
        birimFiyat: 2.9,
        olcumAraligiDk: 10,
        uyeUidler: ['u_cache'],
        olusturmaTarihi: DateTime.utc(2026, 5, 1, 10, 0, 0),
        eskiYol: true,
      );

      final map = panel.toMapWithId();

      expect(map['id'], equals('p_cache'));
      expect(map['ad'], equals('Çatı 2'));
      expect(map['eskiYol'], isTrue);
      expect(map['olusturmaTarihi'], equals(DateTime.utc(2026, 5, 1, 10, 0, 0).millisecondsSinceEpoch));
    });

    test('Panel equality ve hashCode doğru çalışır', () {
      const p1 = Panel(
        id: 'p_eq',
        ad: 'Panel A',
        enlem: 37.0,
        boylam: 36.0,
        birimFiyat: 2.0,
        olcumAraligiDk: 10,
        uyeUidler: ['u1'],
        eskiYol: false,
      );

      const p2 = Panel(
        id: 'p_eq',
        ad: 'Panel A',
        enlem: 37.0,
        boylam: 36.0,
        birimFiyat: 2.0,
        olcumAraligiDk: 10,
        uyeUidler: ['u1'],
        eskiYol: false,
      );

      expect(p1, equals(p2));
      expect(p1.hashCode, equals(p2.hashCode));
    });
  });

  group('Panel konum ve fiyat yedekleri', () {
    Panel make({double enlem = 0, double boylam = 0, double birimFiyat = 0}) => Panel(
          id: 'p1',
          ad: 'Test',
          enlem: enlem,
          boylam: boylam,
          birimFiyat: birimFiyat,
          olcumAraligiDk: 10,
          uyeUidler: const [],
        );

    test('Konum tanımlıysa panelin kendi koordinatları kullanılır', () {
      final p = make(enlem: 39.92, boylam: 32.85);
      expect(p.konumEnlem, 39.92);
      expect(p.konumBoylam, 32.85);
    });

    test('Konum (0,0) ise varsayılan saha koordinatlarına düşer', () {
      final p = make();
      expect(p.konumEnlem, kPanelLatitude);
      expect(p.konumBoylam, kPanelLongitude);
    });

    test('Birim fiyat tanımlıysa kullanılır, değilse varsayılan fiyata düşer', () {
      expect(make(birimFiyat: 3.75).gecerliBirimFiyat, 3.75);
      expect(make().gecerliBirimFiyat, kBirimFiyat);
    });
  });
}
