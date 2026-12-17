import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/screens/access_pending_page.dart';
import 'package:solar_app/screens/login_page.dart';
import 'package:solar_app/services/auth_service.dart';
import 'package:solar_app/widgets/add_device_dialog.dart';

class _Fake implements AuthBackend {
  final signIns = <List<String>>[];
  final signUps = <List<String>>[];
  final joins = <Map<String, String>>[];
  int deletes = 0;
  Object? signInError;
  Object? signUpError;
  Object? joinError;
  JoinResult joinResult = JoinResult.katildi;
  @override
  String? currentUid = 'oturum-uid';

  AuthService service() => AuthService(backend: this);

  @override
  Future<void> signIn(String email, String password) async {
    signIns.add([email, password]);
    if (signInError != null) throw signInError!;
  }

  @override
  Future<String> signUp(String email, String password) async {
    signUps.add([email, password]);
    if (signUpError != null) throw signUpError!;
    currentUid = 'yeni-uid';
    return 'yeni-uid';
  }

  @override
  Future<void> deleteCurrentUser() async {
    deletes++;
    currentUid = null;
  }

  @override
  Future<JoinResult> joinPanel({required String uid, required String panelId, required String kod}) async {
    joins.add({'uid': uid, 'panelId': panelId, 'kod': kod});
    if (joinError != null) throw joinError!;
    return joinResult;
  }
}

FirebaseException _fs(String code) => FirebaseException(plugin: 'cloud_firestore', code: code);

void main() {
  group('AuthService', () {
    test('kullanıcı adı normalleştirilir; cihaz öneki yasaktır', () {
      expect(AuthService.normalizeKullaniciAdi('  Ali.Veli '), 'ali.veli');
      expect(AuthService.normalizeKullaniciAdi('ab'), isNull);
      expect(AuthService.normalizeKullaniciAdi('ali@x'), isNull);
      expect(AuthService.normalizeKullaniciAdi('Cihaz-SOLAR-1'), isNull);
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

    test('register hesabı açar ve doğru kodla panele katılır', () async {
      final f = _Fake();
      final before = AuthService.uyelikDegisti.value;
      await f.service().register(kullaniciAdi: 'Ali', sifre: '123456', cihazId: ' SOLAR-1 ', eslestirmeKodu: ' Kod-48291537 ');
      expect(f.signUps.single, ['ali@solarapp.local', '123456']);
      expect(f.joins.single, {'uid': 'yeni-uid', 'panelId': 'SOLAR-1', 'kod': 'Kod-48291537'});
      expect(f.deletes, 0);
      expect(AuthService.uyelikDegisti.value, before + 1);
    });

    test('eşleştirme başarısızsa yeni hesap silinir', () async {
      final f = _Fake()..joinError = _fs('permission-denied');
      await expectLater(
        f.service().register(kullaniciAdi: 'ali', sifre: '123456', cihazId: 'SOLAR-1', eslestirmeKodu: 'yanlis-kod'),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('eşleştirme kodu hatalı'))),
      );
      expect(f.deletes, 1);
    });

    test('alınmış kullanıcı adı ve geçersiz form', () async {
      final f = _Fake()..signUpError = FirebaseAuthException(code: 'email-already-in-use');
      await expectLater(
        f.service().register(kullaniciAdi: 'ali', sifre: '123456', cihazId: 'S', eslestirmeKodu: '12345678'),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', 'Bu kullanıcı adı alınmış.')),
      );
      expect(f.joins, isEmpty);

      final g = _Fake();
      await expectLater(
        g.service().register(kullaniciAdi: 'a', sifre: '123456', cihazId: 'S', eslestirmeKodu: '1'),
        throwsA(isA<AuthFailure>()),
      );
      await expectLater(
        g.service().register(kullaniciAdi: 'ali', sifre: '123', cihazId: 'S', eslestirmeKodu: '1'),
        throwsA(isA<AuthFailure>()),
      );
      expect(g.signUps, isEmpty);
    });

    test('addDevice oturumdaki kullanıcıyı panele ekler', () async {
      final f = _Fake();
      await f.service().addDevice(cihazId: 'SOLAR-2', eslestirmeKodu: 'Kod-1234567');
      expect(f.joins.single['uid'], 'oturum-uid');
      f.joinError = _fs('not-found');
      await expectLater(
        f.service().addDevice(cihazId: 'YOK', eslestirmeKodu: 'Kod-1234567'),
        throwsA(isA<AuthFailure>()),
      );
      f.currentUid = null;
      await expectLater(
        f.service().addDevice(cihazId: 'SOLAR-2', eslestirmeKodu: 'x'),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('giriş'))),
      );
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
      expect(f.signUps, isEmpty);

      await tester.enterText(fields.at(2), '123456');
      await tester.tap(find.text('Kayıt Ol'));
      await tester.pumpAndSettle();
      expect(f.joins.single['panelId'], 'SOLAR-1');
      expect(find.text('Kayıt Ol'), findsNothing, reason: 'başarılı kayıttan sonra ilk ekrana dönülür');
    });

    testWidgets('Cihaz ekleme penceresi hata gösterir, başarıda true döner', (tester) async {
      final f = _Fake()..joinError = _fs('not-found');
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
      expect(find.textContaining('eşleştirme kodu hatalı'), findsOneWidget);

      f.joinError = null;
      await tester.tap(find.text('Ekle'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(dialog, findsNothing);
    });
  });
}
