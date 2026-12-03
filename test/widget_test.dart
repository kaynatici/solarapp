import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/screens/access_pending_page.dart';
import 'package:solar_app/screens/login_page.dart';

void main() {
  testWidgets('renders the login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    expect(find.text('Solar Dashboard'), findsOneWidget);
    expect(find.byIcon(Icons.wb_sunny_rounded), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('AccessPendingPage bekleyen yetki ekranını doğru çizer ve butonları tetikler', (WidgetTester tester) async {
    bool recheckCalled = false;
    bool logoutCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: AccessPendingPage(
          email: 'test@example.com',
          onRecheck: () => recheckCalled = true,
          onLogout: () => logoutCalled = true,
        ),
      ),
    );

    expect(find.text('Bağlı Cihaz Yok'), findsOneWidget);
    expect(find.text('test@example.com'), findsOneWidget);
    expect(find.textContaining('Cihaz ID ve eşleştirme kodunuzla'), findsOneWidget);
    expect(find.text('Cihaz Ekle'), findsNothing, reason: 'callback verilmezse buton gösterilmez');
    expect(find.text('Tekrar Kontrol Et'), findsOneWidget);
    expect(find.text('Çıkış Yap'), findsOneWidget);

    await tester.tap(find.text('Tekrar Kontrol Et'));
    await tester.pump();
    expect(recheckCalled, isTrue);

    await tester.tap(find.text('Çıkış Yap'));
    await tester.pump();
    expect(logoutCalled, isTrue);
  });

  testWidgets('AccessPendingPage hata durumunda hata mesajını ve Tekrar Dene butonunu gösterir', (WidgetTester tester) async {
    bool retryCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: AccessPendingPage(
          email: 'test@example.com',
          errorMessage: 'Ağ bağlantısı kurulamadı',
          onRecheck: () => retryCalled = true,
        ),
      ),
    );

    expect(find.text('Bağlantı Hatası'), findsOneWidget);
    expect(find.textContaining('Ağ bağlantısı kurulamadı'), findsOneWidget);
    expect(find.text('Tekrar Dene'), findsOneWidget);

    await tester.tap(find.text('Tekrar Dene'));
    await tester.pump();
    expect(retryCalled, isTrue);
  });
}

