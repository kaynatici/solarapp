import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/screens/dashboard/live_tab.dart';
import 'package:solar_app/widgets/live/live_cards.dart';

// Öğle vakti: gece modu devreye girmez
final DateTime kNow = DateTime(2026, 6, 15, 12, 30);

SolarData olcum(DateTime t, {double guc = 0.69, double gerilim = 4.77, double akim = 0.14, double isinim = 460}) =>
    SolarData(
      time: t,
      ortamSicaklik: 10.8,
      ortamNem: 55,
      panelSicaklik: 24.1,
      akim: akim,
      gerilim: gerilim,
      isinim: isinim,
      rawGuc: guc,
    );

/// [count] adet, [step] aralıklı, en sonuncusu [end] anında olan ölçümler.
List<SolarData> seri(DateTime end, int count, Duration step, {double Function(int i)? guc}) => [
      for (int i = 0; i < count; i++)
        olcum(end.subtract(step * (count - 1 - i)), guc: guc?.call(i) ?? 0.69),
    ];

Future<void> pumpLive(
  WidgetTester tester,
  List<SolarData> series, {
  bool isOffline = false,
  String? errorMessage,
  double birimFiyat = 2.5,
  Size size = const Size(1000, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.resetPhysicalSize());
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: LiveTab(
          series: series,
          isOffline: isOffline,
          errorMessage: errorMessage,
          birimFiyat: birimFiyat,
          clock: () => kNow,
        ),
      ),
    ),
  ));
  // Sayaç ve giriş animasyonları (sonsuz nabız animasyonu yüzünden pumpAndSettle kullanılmaz)
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  group('LiveTab', () {
    testWidgets('Değerler 10 dk ortalaması değil son ham ölçümden gelir', (tester) async {
      final series = [
        olcum(kNow.subtract(const Duration(seconds: 40)), gerilim: 3.00, isinim: 200),
        olcum(kNow.subtract(const Duration(seconds: 20)), gerilim: 4.77, isinim: 460),
      ];
      await pumpLive(tester, series);
      expect(find.text('4.77 V'), findsOneWidget);
      expect(find.text('460 W/m²'), findsOneWidget);
      expect(find.text('0.140 A'), findsOneWidget); // 1 A altı akım 3 ondalık
      expect(find.text('24.1 °C'), findsOneWidget);
      expect(find.text('10.8 °C'), findsOneWidget);
      expect(find.text('%55'), findsOneWidget);
      expect(find.text('Panel Gerilimi'), findsOneWidget);
      expect(find.text('Ortam Nemi'), findsOneWidget);
    });

    testWidgets('Güç ve 10 dakikalık değişimi gösterilir', (tester) async {
      // 20 dakika boyunca 10 sn'de bir; güç 0.57'den 0.69'a çıkıyor
      final series = seri(kNow.subtract(const Duration(seconds: 5)), 121, const Duration(seconds: 10),
          guc: (i) => i <= 60 ? 0.57 : 0.69);
      await pumpLive(tester, series);
      expect(find.text('Üretilen Güç'), findsOneWidget);
      expect(find.text('0.69'), findsOneWidget);
      expect(find.text('+0.12 W'), findsOneWidget);
      expect(find.textContaining('0.69 W ·'), findsOneWidget); // bugünün en yükseği ve saati
    });

    testWidgets('Bugünkü enerji, bu saatin enerjisi ve kazanç hesaplanır', (tester) async {
      // 00:00'dan beri 10 dk'da bir sabit 120 W -> 12.5 saatte 1.5 kWh, bu saat (30 dk) 60 Wh
      final start = DateTime(2026, 6, 15);
      final series = [
        for (var t = start; !t.isAfter(kNow); t = t.add(const Duration(minutes: 10))) olcum(t, guc: 120),
      ];
      await pumpLive(tester, series, birimFiyat: 2.0);
      expect(find.text('Bugün Üretilen Enerji'), findsOneWidget);
      expect(find.text('1.500'), findsOneWidget);
      expect(find.text('kWh'), findsOneWidget);
      expect(find.text('60.0 Wh'), findsOneWidget);
      expect(find.text('3.00 TL'), findsOneWidget);
    });

    testWidgets('Sistem durumu: canlı, gecikme, veri yok, bağlantı yok, hata', (tester) async {
      await pumpLive(tester, [olcum(kNow.subtract(const Duration(seconds: 8)))]);
      expect(find.text('Sistem Durumu'), findsOneWidget);
      expect(find.text('Aktif · 8 sn önce'), findsOneWidget);

      await pumpLive(tester, [olcum(kNow.subtract(const Duration(minutes: 30)))]);
      expect(find.textContaining('Gecikiyor'), findsOneWidget);

      await pumpLive(tester, [olcum(kNow.subtract(const Duration(hours: 3)))]);
      expect(find.textContaining('Veri gelmiyor'), findsOneWidget);

      await pumpLive(tester, [olcum(kNow)], isOffline: true);
      expect(find.text('Bağlı değil'), findsOneWidget);
      expect(find.text('Açık'), findsOneWidget); // offline mod

      await pumpLive(tester, [olcum(kNow)], errorMessage: 'izin reddedildi');
      expect(find.text('Hata'), findsOneWidget); // Firebase
      expect(find.text('Bağlantı hatası'), findsOneWidget); // veri akışı
      expect(find.textContaining('izin reddedildi'), findsOneWidget);
    });

    testWidgets('Durum kutucukları duruma göre renklenir: çalışıyor teal, uyarı turuncu, sorun kırmızı', (tester) async {
      Finder chip(String label, String status) => find.byKey(ValueKey('status_${label}_$status'));

      await pumpLive(tester, [olcum(kNow.subtract(const Duration(seconds: 8)))]);
      expect(chip('İnternet', 'ok'), findsOneWidget);
      expect(chip('Firebase', 'ok'), findsOneWidget);
      expect(chip('Veri Akışı', 'ok'), findsOneWidget);
      expect(chip('Offline Mod', 'ok'), findsOneWidget);

      await pumpLive(tester, [olcum(kNow.subtract(const Duration(minutes: 30)))]);
      expect(chip('Veri Akışı', 'warn'), findsOneWidget);

      await pumpLive(tester, [olcum(kNow.subtract(const Duration(hours: 3)))]);
      expect(chip('Veri Akışı', 'bad'), findsOneWidget);

      await pumpLive(tester, [olcum(kNow)], isOffline: true);
      expect(chip('İnternet', 'bad'), findsOneWidget);
      expect(chip('Firebase', 'warn'), findsOneWidget);
      expect(chip('Offline Mod', 'warn'), findsOneWidget);

      await pumpLive(tester, [olcum(kNow)], errorMessage: 'izin reddedildi');
      expect(chip('Firebase', 'bad'), findsOneWidget);
    });

    testWidgets('Dar ekranda büyük kartlar alt alta dizilir, taşma olmaz', (tester) async {
      final series = seri(kNow, 30, const Duration(minutes: 2));
      await pumpLive(tester, series, size: const Size(360, 2400));
      expect(tester.takeException(), isNull);
      expect(find.byType(MiniMetricCard), findsNWidgets(6));
      final power = tester.getTopLeft(find.byType(PowerHeroCard));
      final energy = tester.getTopLeft(find.byType(EnergyCard));
      expect(energy.dy, greaterThan(power.dy));
    });

    test('Ölçüm kartı sütun sayısı', () {
      expect(LiveTab.metricColumns(900), 3);
      expect(LiveTab.metricColumns(560), 3);
      expect(LiveTab.metricColumns(360), 2);
      expect(LiveTab.metricColumns(320), 2);
      expect(LiveTab.metricColumns(270), 1);
    });
  });
}
