import 'package:cloud_functions/cloud_functions.dart';

import 'auth_service.dart';

/// Beklenen üretim kalibrasyonunu sıfırlar (ör. panel temizlendikten sonra).
class CalibrationService {
  final CallableInvoker? _call;

  CalibrationService({CallableInvoker? call}) : _call = call;

  Future<void> reset(String panelId) async {
    try {
      if (_call != null) {
        await _call('kalibrasyonuSifirla', {'panelId': panelId});
      } else {
        await FirebaseFunctions.instanceFor(region: AuthService.functionsRegion)
            .httpsCallable('kalibrasyonuSifirla')
            .call({'panelId': panelId});
      }
    } on FirebaseFunctionsException catch (e) {
      throw AuthFailure(AuthService.functionsMessage(e.code, e.message));
    }
  }
}
