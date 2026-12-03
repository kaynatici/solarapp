import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/screens/access_pending_page.dart';
import 'package:solar_app/screens/login_page.dart';
import 'package:solar_app/services/auth_service.dart';
import 'package:solar_app/widgets/add_device_dialog.dart';

class _Fake {
  final calls = <String, Map<String, dynamic>>{};
  final signIns = <List<String>>[];
  Object? callError;
  Object? signInError;

  AuthService service() => AuthService(
        call: (name, data) async {
          calls[name] = data;
          if (callError != null) throw callError!;
          return {'ok': true};
        },
        signIn: (email, password) async {
          signIns.add([email, password]);
          if (signInError != null) throw signInError!;
        },
      );
}

void main() {
  group('AuthService', () {
    test('kullanıcı adı normalleştirilir ve sunucuyla aynı e-postaya çevrilir', () {
      expect(AuthService.normalizeKullaniciAdi('  Ali.Veli '), 'ali.veli');
      expect(AuthService.normalizeKullaniciAdi('ab'), isNull);
      expect(AuthService.normalizeKullaniciAdi('ali@x'), isNull);
      expect(AuthService.emailFor('ali'), 'ali@solarapp.local');
      expect(AuthService.displayName('ali@solarapp.local'), 'ali');
      expect(AuthService.displayName('eski@gmail.com'), 'eski@gmail.com');
      expect(AuthService.displayName(null), '');
    });

    test('login kullanıcı adını e-postaya çevirir; e-posta girilirse olduğu gibi kullanır', () async {
      final f = _Fake();
      await f.service().login(' Kaynatici ', 'sifre123');
      await f.service().login('eski@gmail.com', 'x');
      expect(f.signIns, [
        ['kaynatici@solarapp.local', 'sifre123'],
        ['eski@gmail.com', 'x'],
      ]);
    });

    test('login hataları anlaşılır mesaja çevrilir', () async {
      final f = _Fake()..signInError = FirebaseAuthException(code: 'invalid-credential');
      expect(
        () => f.service().login('ali', 'yanlis'),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', 'Kullanıcı adı veya şifre hatalı.')),
      );
      expect(() => _Fake().service().login('', ''), throwsA(isA<AuthFailure>()));
    });

    test('register sunucuyu çağırır, ardından oturum açar', () async {
      final f = _Fake();
      await f.service().register(kullaniciAdi: 'Ali', sifre: '123456', cihazId: ' SOLAR-1 ', eslestirmeKodu: ' 482915 ');
      expect(f.calls['kayitOl'], {'kullaniciAdi': 'ali', 'sifre': '123456', 'cihazId': 'SOLAR-1', 'eslestirmeKodu': '482915'});
      expect(f.signIns.single, ['ali@solarapp.local', '123456']);
    });

    test('register istemci tarafında geçersiz formu sunucuya göndermez', () async {
      final f = _Fake();
      await expectLater(
        f.service().register(kullaniciAdi: 'a', sifre: '123456', cihazId: 'S', eslestirmeKodu: '1'),
        throwsA(isA<AuthFailure>()),
      );
      await expectLater(
        f.service().register(kullaniciAdi: 'ali', sifre: '123', cihazId: 'S', eslestirmeKodu: '1'),
        throwsA(isA<AuthFailure>()),
      );
      expect(f.calls, isEmpty);
    });

    test('sunucu hata kodları mesaja çevrilir', () async {
      final f = _Fake()..callError = FirebaseFunctionsException(code: 'permission-denied', message: 'x');
      await expectLater(
        f.service().addDevice(cihazId: 'SOLAR-1', eslestirmeKodu: '000000'),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', 'Eşleştirme kodu hatalı.')),
      );
      expect(AuthService.functionsMessage('already-exists', null), contains('alınmış'));
      expect(AuthService.functionsMessage('resource-exhausted', null), contains('bir saat'));
    });
  });

  group('Ekranlar', () {
    testWidgets('Giriş ekranı kullanıcı adıyla giriş yapar ve kayıt ekranına geçer', (tester) async {
      final f = _Fake();
      await tester.pumpWidget(MaterialApp(home: LoginPage(authService: f.service())));

      expect(find.text('Kullanıcı adı'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'ali');
      await tester.enterText(find.byType(TextField).at(1), 'sifre1');
      await tester.tap(find.text('Giriş Yap'));
      await tester.pumpAndSettle();
      expect(f.signIns.single, ['ali@solarapp.local', 'sifre1']);

      await tester.tap(find.textContaining('kayıt olun'));
      await tester.pumpAndSettle();
      expect(find.text('Kayıt Ol'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(5));
    });

    testWidgets('Kayıt ekranı şifreler eşleşmezse sunucuyu çağırmaz, eşleşirse kaydeder ve geri döner', (tester) async {
      final f = _Fake();
      await tester.pumpWidget(MaterialApp(home: LoginPage(authService: f.service())));
      await tester.tap(find.textContaining('kayıt olun'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'ali');
      await tester.enterText(fields.at(1), '123456');
      await tester.enterText(fields.at(2), '654321');
      await tester.enterText(fields.at(3), 'SOLAR-1');
      await tester.enterText(fields.at(4), '482915');
      await tester.ensureVisible(find.text('Kayıt Ol'));
      await tester.tap(find.text('Kayıt Ol'));
      await tester.pump();
      expect(find.text('Şifreler eşleşmiyor.'), findsOneWidget);
      expect(f.calls, isEmpty);

      await tester.enterText(fields.at(2), '123456');
      await tester.tap(find.text('Kayıt Ol'));
      await tester.pumpAndSettle();
      expect(f.calls['kayitOl']?['cihazId'], 'SOLAR-1');
      expect(find.text('Kayıt Ol'), findsNothing, reason: 'başarılı kayıttan sonra ilk ekrana dönülür');
    });

    testWidgets('Cihaz ekleme penceresi hata gösterir, başarıda true döner', (tester) async {
      final f = _Fake()..callError = FirebaseFunctionsException(code: 'not-found', message: 'x');
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => AccessPendingPage(
            email: 'ali',
            onRecheck: () {},
            onAddDevice: () async => result = await showAddDeviceDialog(context, authService: f.service()),
          ),
        ),
      ));

      await tester.tap(find.text('Cihaz Ekle'));
      await tester.pumpAndSettle();
      final dialog = find.byType(AddDeviceDialog);
      await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)).at(0), 'SOLAR-9');
      await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)).at(1), '123456');
      await tester.tap(find.text('Ekle'));
      await tester.pumpAndSettle();
      expect(find.textContaining('cihaz bulunamadı'), findsOneWidget);

      f.callError = null;
      await tester.tap(find.text('Ekle'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(dialog, findsNothing);
    });
  });
}
