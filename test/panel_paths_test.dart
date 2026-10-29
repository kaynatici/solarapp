import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/services/panel_paths.dart';

void main() {
  group('PanelPaths Tests', () {
    test('Legacy panel (eskiYol=true) yolları eski sabit yollarla BİREBİR aynıdır', () {
      const legacyPanel = Panel(
        id: Panel.legacyId,
        ad: 'Mevcut Çatı Paneli',
        enlem: 37.585,
        boylam: 36.937,
        birimFiyat: 2.85,
        olcumAraligiDk: 10,
        uyeUidler: ['uid_1'],
        eskiYol: true,
      );

      final paths = PanelPaths(legacyPanel);

      expect(paths.dakikalikPath, equals('sensorVerisi/olcumler/dakikalik'));
      expect(paths.saatlikPath, equals('sensorVerisi/olcumler/saatlik'));
      expect(paths.bildirimlerPath, equals('bildirimler'));
    });

    test('Yeni panel (eskiYol=false) yolları paneller/{id}/ alt koleksiyonlarına yönlendirilir', () {
      const newPanel = Panel(
        id: 'panel_42',
        ad: 'Güneş Tarlası 1',
        enlem: 38.0,
        boylam: 35.0,
        birimFiyat: 2.5,
        olcumAraligiDk: 15,
        uyeUidler: ['uid_test'],
        eskiYol: false,
      );

      final paths = PanelPaths(newPanel);

      expect(paths.dakikalikPath, equals('paneller/panel_42/dakikalik'));
      expect(paths.saatlikPath, equals('paneller/panel_42/saatlik'));
      expect(paths.bildirimlerPath, equals('paneller/panel_42/bildirimler'));
    });

    test('PanelPaths equality ve hashCode panel kimliği ve eskiYol alanına dayanır', () {
      const p1 = Panel(
        id: 'p1',
        ad: 'Panel 1',
        enlem: 0,
        boylam: 0,
        birimFiyat: 0,
        olcumAraligiDk: 10,
        uyeUidler: [],
        eskiYol: false,
      );
      const p2 = Panel(
        id: 'p1',
        ad: 'Panel 1 Güncellendi',
        enlem: 0,
        boylam: 0,
        birimFiyat: 0,
        olcumAraligiDk: 10,
        uyeUidler: [],
        eskiYol: false,
      );

      final paths1 = PanelPaths(p1);
      final paths2 = PanelPaths(p2);

      expect(paths1, equals(paths2));
      expect(paths1.hashCode, equals(paths2.hashCode));
    });
  });
}
