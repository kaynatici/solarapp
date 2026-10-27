import 'package:cloud_firestore/cloud_firestore.dart';

/// Firestore'dan gelen `zaman_damgasi` değerini (Timestamp, int veya String)
/// güvenli biçimde [DateTime]'a çevirir.
DateTime parseZdToDateTime(dynamic raw) {
  if (raw is Timestamp) return raw.toDate();
  if (raw is int) {
    // 13 hane = milisaniye (epoch ms), 10 hane = saniye (epoch s)
    return raw > 1000000000000
        ? DateTime.fromMillisecondsSinceEpoch(raw)
        : DateTime.fromMillisecondsSinceEpoch(raw * 1000);
  }
  if (raw is String) return DateTime.tryParse(raw) ?? DateTime.now();
  return DateTime.now();
}

class SolarData {
  final DateTime time;
  final double ortamSicaklik;
  final double ortamNem;
  final double panelSicaklik;
  final double akim;
  final double gerilim;
  final double isinim;
  final double? rawGuc;

  SolarData({
    required this.time,
    required this.ortamSicaklik,
    required this.ortamNem,
    required this.panelSicaklik,
    required this.akim,
    required this.gerilim,
    required this.isinim,
    this.rawGuc,
  });

  double get guc => rawGuc ?? (akim * gerilim);

  Map<String, dynamic> toJson() => {
        'zaman_damgasi': time.millisecondsSinceEpoch,
        'ortam_sicaklik': ortamSicaklik,
        'ortam_nem': ortamNem,
        'panel_sicaklik': panelSicaklik,
        'akim': akim,
        'gerilim': gerilim,
        'isinim': isinim,
        if (rawGuc != null) 'uretim': rawGuc,
      };

  /// Sayısal alanları güvenle double'a dönüştürür.
  /// num, int, double ya da virgüllü/noktalı String gelse dahi num.tryParse ile çökmeden parse eder.
  static double _parseSafeDouble(dynamic value, [double defaultValue = 0.0]) {
    if (value == null) return defaultValue;
    if (value is num) return value.toDouble();
    if (value is String) {
      final sanitized = value.trim().replaceAll(',', '.');
      return double.tryParse(sanitized) ?? (num.tryParse(sanitized)?.toDouble() ?? defaultValue);
    }
    return defaultValue;
  }

  /// Farklı sensör veya veritabanı sürümlerinden gelebilecek ışınım/isima anahtarlarını ayıklar.
  static double _extractIsinim(Map<String, dynamic> json) {
    final dynamic rawValue = json['isinim'] ??
        json['isima'] ??
        json['ışınım'] ??
        json['Işınım'] ??
        json['isinim_uretim'] ??
        json['irradiance'];
    return _parseSafeDouble(rawValue);
  }

  /// Farklı anahtarlarla gelebilecek anlık üretim/güç değerini ayıklar.
  static double? _extractRawGuc(Map<String, dynamic> json) {
    final dynamic rawValue = json['uretim'] ??
        json['üretim'] ??
        json['guc'] ??
        json['Güç'] ??
        json['power_w'];
    if (rawValue == null) return null;
    return _parseSafeDouble(rawValue);
  }

  factory SolarData.fromJson(Map<String, dynamic> json) {
    final DateTime parsedTime = parseZdToDateTime(json['zaman_damgasi']);

    return SolarData(
      time: parsedTime,
      ortamSicaklik: _parseSafeDouble(json['ortam_sicaklik']),
      ortamNem: _parseSafeDouble(json['ortam_nem']),
      panelSicaklik: _parseSafeDouble(json['panel_sicaklik']),
      akim: _parseSafeDouble(json['akim']),
      gerilim: _parseSafeDouble(json['gerilim']),
      isinim: _extractIsinim(json),
      rawGuc: _extractRawGuc(json),
    );
  }
}
