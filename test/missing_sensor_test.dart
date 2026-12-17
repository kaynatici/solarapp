import 'package:excel/excel.dart' hide Border;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/chart_config.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/screens/dashboard/live_tab.dart';
import 'package:solar_app/services/export_service.dart';
import 'package:solar_app/utils/chart_utils.dart';
import 'package:solar_app/utils/history_chart_builder.dart';

final DateTime _day = DateTime(2026, 6, 15);

Map<String, dynamic> _doc(int minute, {double? isinim}) => {
      'zaman_damgasi': _day.add(Duration(hours: 12, minutes: minute)).millisecondsSinceEpoch,
      'akim': 0.15,
      'gerilim': 5.0,
      'guc': 0.75,
      'ortam_sicaklik': 25.6,
      'ortam_nem': 35.5,
      'panel_sicaklik': 25.3,
      'isinim': ?isinim,
    };

SolarData _olcum(int minute, {double? isinim}) => SolarData.fromJsonOrNull(_doc(minute, isinim: isinim))!;

void main() {
  testWidgets('Anlık: gelmeyen ışınım 0 değil "Veri yok" görünür', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LiveTab(series: [_olcum(0)], clock: () => _day.add(const Duration(hours: 12, minutes: 1))),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Veri yok'), findsOneWidget);
    expect(find.text('0 W/m²'), findsNothing);
    expect(find.text('25.6 °C'), findsOneWidget);
  });

  test('Ortalama: eksik değer 0 sayılmaz, hepsi eksikse sonuç da eksiktir', () {
    final avg = ChartUtils.averageBlockData(_day, [_olcum(0, isinim: 600), _olcum(1)]);
    expect(avg.isinim, 600);
    expect(avg.gerilim, 5.0);
    expect(ChartUtils.averageBlockData(_day, [_olcum(0), _olcum(1)]).isinim, isNull);
    expect(ChartUtils.downsampleSeries([_olcum(0), _olcum(1)], targetCount: 1).single.isinim, isNull);
  });

  test('Geçmiş grafiği: eksik ölçümde çizgi kesilir, 0 çizilmez', () {
    LineChartData build(List<SolarData> data) => buildHistoryChartData(
          data: data,
          config: ChartConfig(id: 'a', title: 'T', xParameter: 'Zaman', y1Parameter: 'Işınım', y1Color: Colors.teal),
          day: _day,
          isDark: false,
        );
    final spots = build([_olcum(0, isinim: 500), _olcum(10), _olcum(20), _olcum(30, isinim: 520)]).lineBarsData.single.spots;
    expect(spots.length, 3);
    expect(spots[0].y, 500);
    expect(spots[1].isNull(), isTrue);
    expect(spots[2].y, 520);
    // Sensör gün boyu yoksa çökmez
    expect(build([_olcum(0), _olcum(10)]).lineBarsData.single.spots, isEmpty);
  });

  test('Excel: eksik sensörün hücresi boştur', () {
    final sheet = ExportService.buildExcelDocument([_doc(0), _doc(10, isinim: 480)])['Solar_Veriler'];
    CellValue? isinim(int row) =>
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 7, rowIndex: row)).value;
    expect(isinim(1), isNull);
    expect((isinim(2) as DoubleCellValue).value, 480);
  });
}
