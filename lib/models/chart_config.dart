import 'package:flutter/material.dart';

class ChartConfig {
  String xParameter;
  String y1Parameter;
  String? y2Parameter;
  bool isNormalized;
  Color y1Color;
  Color? y2Color;
  String timeWindow; // '15dk', '1sa', '6sa', '24sa'
  /// Geçmiş grafiğinde önceki günün Y1 eğrisi soluk olarak gösterilir.
  bool compareYesterday;

  ChartConfig({
    required this.xParameter,
    required this.y1Parameter,
    this.y2Parameter,
    this.isNormalized = false,
    this.y1Color = const Color(0xFF00897B),
    this.y2Color = Colors.blue,
    this.timeWindow = '1sa',
    this.compareYesterday = false,
  });

  Duration get windowDuration {
    switch (timeWindow) {
      case '15dk':
        return const Duration(minutes: 15);
      case '6sa':
        return const Duration(hours: 6);
      case '24sa':
        return const Duration(hours: 24);
      case '1sa':
      default:
        return const Duration(hours: 1);
    }
  }

  Map<String, dynamic> toJson() => {
        'xParameter': xParameter,
        'y1Parameter': y1Parameter,
        'y2Parameter': y2Parameter,
        'isNormalized': isNormalized,
        // ignore: deprecated_member_use
        'y1Color': y1Color.value,
        // ignore: deprecated_member_use
        'y2Color': y2Color?.value,
        'timeWindow': timeWindow,
        'compareYesterday': compareYesterday,
      };

  factory ChartConfig.fromJson(Map<String, dynamic> json) {
    int? parseColor(dynamic value) {
      if (value == null) return null;
      if (value is int) return value;
      if (value is String) {
        return int.tryParse(value) ?? int.tryParse(value.replaceFirst('#', '0x'));
      }
      return null;
    }

    return ChartConfig(
      xParameter: json['xParameter'] ?? 'Zaman',
      y1Parameter: json['y1Parameter'] ?? 'Güç',
      y2Parameter: json['y2Parameter'],
      isNormalized: json['isNormalized'] ?? false,
      y1Color: Color(parseColor(json['y1Color']) ?? 0xFF00897B),
      y2Color: json['y2Color'] != null
          ? (parseColor(json['y2Color']) != null ? Color(parseColor(json['y2Color'])!) : null)
          : null,
      timeWindow: json['timeWindow'] ?? '1sa',
      compareYesterday: json['compareYesterday'] == true,
    );
  }
}
