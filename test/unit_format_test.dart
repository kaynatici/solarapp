import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/utils/unit_format.dart';

void main() {
  test('1 kWh altı enerji Wh olarak gösterilir', () {
    expect(energyDisplay(0.0081).toString(), '8.10 Wh');
    expect(energyDisplay(0.25).toString(), '250.0 Wh');
    expect(energyDisplay(12.345).toString(), '12.35 kWh');
  });

  test('Küçük güç iki ondalık, 1 kW üstü kW gösterilir', () {
    expect(powerDisplay(1.8).toString(), '1.80 W');
    expect(powerDisplay(250).toString(), '250.0 W');
    expect(livePowerDisplay(3500).toString(), '3.500 kW');
    expect(livePowerDisplay(0.42).toString(), '0.42 W');
  });
}
