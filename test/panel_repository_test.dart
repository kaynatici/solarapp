import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/services/panel_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PanelRepository - resolveActivePanel Tests', () {
    const legacyPanel = Panel(
      id: Panel.legacyId,
      ad: 'Eski Panel',
      enlem: 37.0,
      boylam: 36.0,
      birimFiyat: 2.0,
      olcumAraligiDk: 10,
      uyeUidler: ['user1'],
      eskiYol: true,
    );

    const secondPanel = Panel(
      id: 'panel_b',
      ad: 'Yeni Panel B',
      enlem: 38.0,
      boylam: 37.0,
      birimFiyat: 2.5,
      olcumAraligiDk: 15,
      uyeUidler: ['user1'],
      eskiYol: false,
    );

    test('Boş panel listesi için null döner', () {
      final active = PanelRepository.resolveActivePanel(
        userPanels: [],
        savedPanelId: 'any_id',
      );
      expect(active, isNull);
    });

    test('Kayıtlı panel listede varsa o paneli seçer', () {
      final active = PanelRepository.resolveActivePanel(
        userPanels: [legacyPanel, secondPanel],
        savedPanelId: 'panel_b',
      );
      expect(active, equals(secondPanel));
    });

    test('Kayıtlı panel null veya boşsa ilk paneli seçer', () {
      final activeNull = PanelRepository.resolveActivePanel(
        userPanels: [legacyPanel, secondPanel],
        savedPanelId: null,
      );
      expect(activeNull, equals(legacyPanel));

      final activeEmpty = PanelRepository.resolveActivePanel(
        userPanels: [secondPanel, legacyPanel],
        savedPanelId: '',
      );
      expect(activeEmpty, equals(secondPanel));
    });

    test('Kayıtlı panel silinmişse veya listede yoksa ilk panele fallback yapar', () {
      final active = PanelRepository.resolveActivePanel(
        userPanels: [legacyPanel, secondPanel],
        savedPanelId: 'silinmis_panel_id',
      );
      expect(active, equals(legacyPanel));
    });
  });

  group('PanelRepository - SharedPreferences & Cache Tests', () {
    late PanelRepository repo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      repo = PanelRepository();
    });

    test('getSelectedPanelId ve setSelectedPanelId doğru çalışır', () async {
      final prefs = await SharedPreferences.getInstance();

      expect(repo.getSelectedPanelId(prefs), isNull);

      await repo.setSelectedPanelId(prefs, 'panel_123');
      expect(repo.getSelectedPanelId(prefs), equals('panel_123'));
    });

    test('encodePanels ve parseCachedPanels gidiş-dönüş testi (round-trip)', () {
      final panels = [
        Panel(
          id: 'p1',
          ad: 'Panel Bir',
          enlem: 37.5,
          boylam: 36.8,
          birimFiyat: 2.7,
          olcumAraligiDk: 10,
          uyeUidler: ['u1', 'u2'],
          olusturmaTarihi: DateTime.utc(2026, 5, 1, 10, 0, 0),
          eskiYol: true,
        ),
        Panel(
          id: 'p2',
          ad: 'Panel İki',
          enlem: 38.0,
          boylam: 37.0,
          birimFiyat: 3.0,
          olcumAraligiDk: 15,
          uyeUidler: ['u1'],
          olusturmaTarihi: DateTime.utc(2026, 5, 2, 11, 0, 0),
          eskiYol: false,
        ),
      ];

      final encoded = PanelRepository.encodePanels(panels);
      final decoded = PanelRepository.parseCachedPanels(encoded);

      expect(decoded.length, equals(2));
      expect(decoded[0].id, equals('p1'));
      expect(decoded[0].ad, equals('Panel Bir'));
      expect(decoded[0].enlem, equals(37.5));
      expect(decoded[0].boylam, equals(36.8));
      expect(decoded[0].birimFiyat, equals(2.7));
      expect(decoded[0].olcumAraligiDk, equals(10));
      expect(decoded[0].eskiYol, isTrue);
      expect(decoded[0].uyeUidler, containsAll(['u1', 'u2']));

      expect(decoded[1].id, equals('p2'));
      expect(decoded[1].ad, equals('Panel İki'));
      expect(decoded[1].eskiYol, isFalse);
    });

    test('parseCachedPanels: null, boş string, whitespace boş liste döner', () {
      expect(PanelRepository.parseCachedPanels(null), isEmpty);
      expect(PanelRepository.parseCachedPanels(''), isEmpty);
      expect(PanelRepository.parseCachedPanels('   '), isEmpty);
    });

    test('parseCachedPanels: bozuk JSON veya liste olmayan JSON çökme olmadan yakalanır ve boş liste döner', () {
      expect(PanelRepository.parseCachedPanels('{invalid json...'), isEmpty);
      expect(PanelRepository.parseCachedPanels('{"id": "p1"}'), isEmpty);
      expect(PanelRepository.parseCachedPanels('12345'), isEmpty);
    });

    test('saveCachedPanels ve getCachedPanels UID bazlı çalışır: A yazar, B okursa boş döner; çıkışta silinir', () async {
      final prefs = await SharedPreferences.getInstance();

      expect(repo.getCachedPanels(prefs, 'user_a'), isEmpty);
      expect(repo.getCachedPanels(prefs, 'user_b'), isEmpty);

      const panel = Panel(
        id: 'legacy',
        ad: 'Çatı',
        enlem: 37.0,
        boylam: 36.0,
        birimFiyat: 2.8,
        olcumAraligiDk: 10,
        uyeUidler: ['user_a'],
        eskiYol: true,
      );

      // A kullanıcısı kaydeder
      await repo.saveCachedPanels(prefs, 'user_a', [panel]);

      // A okuyabilir
      final cachedA = repo.getCachedPanels(prefs, 'user_a');
      expect(cachedA.length, equals(1));
      expect(cachedA.first.id, equals('legacy'));
      expect(cachedA.first.ad, equals('Çatı'));

      // B okuduğunda boş döner (kullanıcı izolasyonu)
      final cachedB = repo.getCachedPanels(prefs, 'user_b');
      expect(cachedB, isEmpty);

      // Çıkışta A'nın önbelleği silinir
      await repo.clearCachedPanels(prefs, 'user_a');
      expect(repo.getCachedPanels(prefs, 'user_a'), isEmpty);
    });
  });
}
