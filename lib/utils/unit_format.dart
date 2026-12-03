/// Küçük (birkaç W'lık) ve büyük paneller için okunur enerji/güç gösterimi.
class DisplayQuantity {
  final double value;
  final String unit;
  final int decimals;
  const DisplayQuantity(this.value, this.unit, this.decimals);

  @override
  String toString() => '${value.toStringAsFixed(decimals)} $unit';
}

/// 1 kWh altındaki enerjiyi Wh olarak gösterir (ör. 0,008 kWh -> "8.00 Wh").
DisplayQuantity energyDisplay(double kwh, {int kwhDecimals = 2}) {
  final abs = kwh.abs();
  if (abs >= 1) return DisplayQuantity(kwh, 'kWh', kwhDecimals);
  final wh = kwh * 1000;
  return DisplayQuantity(wh, 'Wh', wh.abs() < 10 ? 2 : 1);
}

/// 10 W altındaki gücü iki ondalıkla gösterir (ör. 1,8 W'lık panel).
DisplayQuantity powerDisplay(double watts) =>
    DisplayQuantity(watts, 'W', watts.abs() < 10 ? 2 : 1);

/// Anlık güç: 1 kW ve üstü kW (3 ondalık), altı W.
DisplayQuantity livePowerDisplay(double watts) =>
    watts.abs() >= 1000 ? DisplayQuantity(watts / 1000, 'kW', 3) : powerDisplay(watts);
