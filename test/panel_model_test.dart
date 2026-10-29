import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/panel.dart';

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
  });
}
