import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/screens/solar_dashboard_page.dart';
import 'package:solar_app/services/fcm_service.dart';
import 'package:solar_app/services/live_series_service.dart';
import 'package:solar_app/services/solar_repository.dart';
import 'package:solar_app/utils/cache_parser.dart';

class _Repo extends SolarRepository {
  @override
  Future<void> detectTimestampType() async {}

  @override
  Stream<Map<String, dynamic>?> panelDocStream() => const Stream.empty();
}

class _Fcm extends FcmService {
  _Fcm() : super(repository: _Repo(), setupHandler: () async {});
}

void main() {
  const banner = 'İnternet bağlantısı kesildi.';

  testWidgets('Açıkken kopan bağlantı algılanır, son veriler kalır, bağlantı dönünce uyarı kalkar', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Firebase olmayan testte veriler önbellekten gelir
    SharedPreferences.setMockInitialValues({
      PanelCacheKeys.flagMigratedV2: true,
      PanelCacheKeys.history('legacy'): encodeCachedHistory([
        SolarData(
          time: DateTime.now().subtract(const Duration(minutes: 2)),
          ortamSicaklik: 20,
          ortamNem: 40,
          panelSicaklik: 30,
          akim: 1,
          gerilim: 12,
          isinim: 500,
          rawGuc: 12,
        ),
      ]),
    });

    bool internet = true;
    await tester.pumpWidget(MaterialApp(
      home: SolarDashboardPage(
        repository: _Repo(),
        fcmService: _Fcm(),
        internetChecker: () async => internet,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(banner), findsNothing);
    expect(find.text('Üretilen Güç'), findsOneWidget);

    internet = false;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.text(banner), findsNothing, reason: 'tek başarısız kontrol yeterli değildir');

    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(banner), findsOneWidget);
    expect(find.text('Üretilen Güç'), findsOneWidget, reason: 'eldeki veriler gizlenmez');

    internet = true;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(banner), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('LiveSeriesService bağlantı değişimini yalnızca durum değişince bildirir', () {
    final service = LiveSeriesService(repository: _Repo());
    int count = 0;
    service.addListener(() => count++);
    service.setConnected(true);
    expect(count, 0);
    service.setConnected(false);
    service.setConnected(false);
    expect(service.isConnected, isFalse);
    expect(count, 1);
    service.dispose();
    service.setConnected(true); // dispose sonrası hata vermez
  });
}
