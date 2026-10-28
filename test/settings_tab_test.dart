import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/screens/dashboard/settings_tab.dart';

void main() {
  group('SettingsTab Widget Tests', () {
    testWidgets('Tüm bildirim switchleri doğru anahtarla callback tetikler', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final Map<String, bool> changedSettings = {};
      bool themeChangedValue = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsTab(
                isDark: false,
                onThemeChanged: (v) => themeChangedValue = v,
                notifyPowerDrop: true,
                notifyConnectivity: true,
                notifyFirebaseDelay: true,
                notifyUretimDurdu: true,
                notifyKusPisleme: true,
                notifyTozPisleme: true,
                onNotifyChanged: (key, value) => changedSettings[key] = value,
                onClearCache: () {},
                cacheSizeStr: '2.5 MB',
                onResetCharts: () {},
                appVersion: 'v1.0.0',
                isOffline: false,
                lastDataTimeStr: '27.10.2026 15:00',
                userEmail: 'user@test.com',
                userUid: 'uid_123',
                onLogout: () {},
              ),
            ),
          ),
        ),
      );

      // Toplam 7 switch bulunmalı (1 tema + 6 bildirim)
      expect(find.byType(Switch), findsNWidgets(7));

      // 1. Tema Switch'i
      final temaSwitch = find.widgetWithText(ListTile, 'Koyu Tema');
      expect(temaSwitch, findsOneWidget);
      await tester.tap(find.descendant(of: temaSwitch, matching: find.byType(Switch)));
      await tester.pump();
      expect(themeChangedValue, isTrue);

      // 2. notifyPowerDrop
      final powerDropTile = find.widgetWithText(ListTile, 'Güç Düşüşü Uyarısı');
      await tester.tap(find.descendant(of: powerDropTile, matching: find.byType(Switch)));
      await tester.pump();
      expect(changedSettings['notifyPowerDrop'], isFalse);

      // 3. notifyConnectivity
      final connectivityTile = find.widgetWithText(ListTile, 'Bağlantı Uyarısı');
      await tester.tap(find.descendant(of: connectivityTile, matching: find.byType(Switch)));
      await tester.pump();
      expect(changedSettings['notifyConnectivity'], isFalse);

      // 4. notifyFirebaseDelay
      final delayTile = find.widgetWithText(ListTile, 'Firebase Gecikme Uyarısı');
      await tester.tap(find.descendant(of: delayTile, matching: find.byType(Switch)));
      await tester.pump();
      expect(changedSettings['notifyFirebaseDelay'], isFalse);

      // 5. notifyUretimDurdu
      final uretimDurduTile = find.widgetWithText(ListTile, 'Panel Üretim Durdu Uyarısı');
      await tester.tap(find.descendant(of: uretimDurduTile, matching: find.byType(Switch)));
      await tester.pump();
      expect(changedSettings['notifyUretimDurdu'], isFalse);

      // 6. notifyKusPisleme
      final kusTile = find.widgetWithText(ListTile, 'Kuş Pisleme Uyarısı');
      await tester.tap(find.descendant(of: kusTile, matching: find.byType(Switch)));
      await tester.pump();
      expect(changedSettings['notifyKusPisleme'], isFalse);

      // 7. notifyTozPisleme
      final tozTile = find.widgetWithText(ListTile, 'Panel Tozlanma Uyarısı');
      await tester.tap(find.descendant(of: tozTile, matching: find.byType(Switch)));
      await tester.pump();
      expect(changedSettings['notifyTozPisleme'], isFalse);
    });

    testWidgets('Sistem bilgileri ve durum metinleri çevrimiçi (isOffline: false) iken doğru gösterilir', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsTab(
                isDark: false,
                onThemeChanged: (_) {},
                notifyPowerDrop: true,
                notifyConnectivity: true,
                notifyFirebaseDelay: true,
                notifyUretimDurdu: true,
                notifyKusPisleme: true,
                notifyTozPisleme: true,
                onNotifyChanged: (key, value) {},
                onClearCache: () {},
                cacheSizeStr: '3.4 MB',
                onResetCharts: () {},
                appVersion: 'v1.0.5+12',
                isOffline: false,
                lastDataTimeStr: '28.10.2026 10:15',
                userEmail: 'solar@example.com',
                userUid: 'abc_789',
                onLogout: () {},
              ),
            ),
          ),
        ),
      );

      // Bilgi alanları
      expect(find.text('v1.0.5+12'), findsOneWidget);
      expect(find.text('Aktif'), findsOneWidget);
      expect(find.text('Bağlı'), findsOneWidget);
      expect(find.text('28.10.2026 10:15'), findsOneWidget);
      expect(find.text('3.4 MB'), findsOneWidget);
      expect(find.text('solar@example.com'), findsOneWidget);
      expect(find.text('UID: abc_789'), findsOneWidget);

      // Çevrimiçi yeşil renk kontrolü
      final aktifTextWidget = tester.widget<Text>(find.text('Aktif'));
      expect(aktifTextWidget.style?.color, equals(Colors.green));
      final bagliTextWidget = tester.widget<Text>(find.text('Bağlı'));
      expect(bagliTextWidget.style?.color, equals(Colors.green));
    });

    testWidgets('Sistem bilgileri çevrimdışı (isOffline: true) iken kırmızı hata metinlerini gösterir', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsTab(
                isDark: true,
                onThemeChanged: (_) {},
                notifyPowerDrop: false,
                notifyConnectivity: false,
                notifyFirebaseDelay: false,
                notifyUretimDurdu: false,
                notifyKusPisleme: false,
                notifyTozPisleme: false,
                onNotifyChanged: (key, value) {},
                onClearCache: () {},
                cacheSizeStr: '0 KB',
                onResetCharts: () {},
                appVersion: 'v1.0.0',
                isOffline: true,
                lastDataTimeStr: '-',
                userEmail: null,
                userUid: null,
                onLogout: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Bağlantı Yok'), findsOneWidget);
      expect(find.text('Bağlı Değil'), findsOneWidget);
      expect(find.text('-'), findsOneWidget);
      expect(find.text('Oturum Açık'), findsOneWidget);
      expect(find.text('UID: -'), findsOneWidget);

      // Çevrimdışı kırmızı renk kontrolü
      final baglantiYokText = tester.widget<Text>(find.text('Bağlantı Yok'));
      expect(baglantiYokText.style?.color, equals(Colors.red));
      final bagliDegilText = tester.widget<Text>(find.text('Bağlı Değil'));
      expect(bagliDegilText.style?.color, equals(Colors.red));
    });

    testWidgets('Buton callbackleri (onClearCache, onResetCharts, onLogout) doğru tetiklenir', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool clearCacheCalled = false;
      bool resetChartsCalled = false;
      bool logoutCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsTab(
                isDark: false,
                onThemeChanged: (_) {},
                notifyPowerDrop: true,
                notifyConnectivity: true,
                notifyFirebaseDelay: true,
                notifyUretimDurdu: true,
                notifyKusPisleme: true,
                notifyTozPisleme: true,
                onNotifyChanged: (key, value) {},
                onClearCache: () => clearCacheCalled = true,
                cacheSizeStr: '100 KB',
                onResetCharts: () => resetChartsCalled = true,
                appVersion: 'v1.0.0',
                isOffline: false,
                lastDataTimeStr: '28.10.2026',
                onLogout: () => logoutCalled = true,
              ),
            ),
          ),
        ),
      );

      // TEMİZLE
      await tester.tap(find.text('TEMİZLE'));
      await tester.pump();
      expect(clearCacheCalled, isTrue);

      // SIFIRLA
      await tester.tap(find.text('SIFIRLA'));
      await tester.pump();
      expect(resetChartsCalled, isTrue);

      // Çıkış Yap
      await tester.tap(find.text('Çıkış Yap'));
      await tester.pump();
      expect(logoutCalled, isTrue);
    });
  });
}
