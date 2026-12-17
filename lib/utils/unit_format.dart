/// Küçük (birkaç W'lık) ve büyük paneller için okunur enerji/güç gösterimi.
class DisplayQuantity {
  final double value;
  final String unit;
  final int decimals;
  const DisplayQuantity(this.value, this.unit, this.decimals);

  @override
  String toString() => '${value.toStringAsFixed(decimals)} $unit';
}

/// Birim fiyat: en az iki, gerekirse dört ondalık (ör. "2.50 TL/kWh", "2.5937 TL/kWh").
String birimFiyatText(double v) {
  final s = v.toStringAsFixed(4).replaceFirst(RegExp(r'0{1,2}$'), '');
  return '$s TL/kWh';
}

/// Kullanıcının yazdığı birim fiyatı okur ("2,59" veya "2.59"); 0'dan büyük ve
/// en fazla 1000 değilse null döner (Firestore kuralıyla aynı üst sınır).
double? parseBirimFiyat(String text) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  return v != null && v > 0 && v <= 1000 ? v : null;
}

/// Bu değerin altındaki V, A, W ve Wh değerleri binde birlik birimle (mV, mA, mW, mWh)
/// gösterilir; aksi halde "0.00" gibi yuvarlanıp kaybolurlar.
const double kMilliThreshold = 0.1;

bool usesMilli(double v) => v != 0 && v.abs() < kMilliThreshold;

/// [v] küçükse binde birlik birimle, değilse [decimals] ondalıkla gösterir
/// (ör. 0,0002 A -> "0.20 mA", 0,058 V -> "58.0 mV").
DisplayQuantity milliDisplay(double v, String unit, int decimals) {
  if (!usesMilli(v)) return DisplayQuantity(v, unit, decimals);
  final m = v * 1000;
  return DisplayQuantity(m, 'm$unit', m.abs() < 10 ? 2 : 1);
}

/// 1 kWh altındaki enerjiyi Wh olarak gösterir (ör. 0,008 kWh -> "8.00 Wh").
DisplayQuantity energyDisplay(double kwh, {int kwhDecimals = 2}) {
  final abs = kwh.abs();
  if (abs >= 1) return DisplayQuantity(kwh, 'kWh', kwhDecimals);
  final wh = kwh * 1000;
  return milliDisplay(wh, 'Wh', wh.abs() < 10 ? 2 : 1);
}

/// 10 W altındaki gücü iki ondalıkla (ör. 1,8 W'lık panel), 0,1 W altını mW gösterir.
DisplayQuantity powerDisplay(double watts) =>
    milliDisplay(watts, 'W', watts.abs() < 10 ? 2 : 1);

/// Anlık güç: 1 kW ve üstü kW (3 ondalık), altı W.
DisplayQuantity livePowerDisplay(double watts) =>
    watts.abs() >= 1000 ? DisplayQuantity(watts / 1000, 'kW', 3) : powerDisplay(watts);
