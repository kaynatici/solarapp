import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'report_constants.dart';

/// Firestore'dan gelen `zaman_damgasi` değerini (Timestamp, num (int/double) veya String)
/// güvenli ve saf biçimde [DateTime]'a çevirir.
///
/// Yalnızca [kMinValidTimestamp] <= t < [kMaxValidTimestamp] (UTC) aralığındaki
/// geçerli tarihler kabul edilir; aralık dışı, null, boş, bozuk veya negatif değerlerde `null` döner.
DateTime? parseZdToDateTime(dynamic raw) {
  if (raw == null) return null;

  DateTime? dt;
  if (raw is Timestamp) {
    dt = raw.toDate();
  } else if (raw is num) {
    if (raw.isNaN || raw.isInfinite || raw <= 0) return null;
    try {
      // 13 hane = milisaniye (epoch ms), 10 hane = saniye (epoch s)
      // 10^12 eşiği (intVal > 1000000000000):
      // 2020-2100 saniye aralığı: ~1.57e9 - 4.10e9 (< 10^12)
      // 2020-2100 milisaniye aralığı: ~1.57e12 - 4.10e12 (> 10^12)
      final int intVal = raw.toInt();
      final ms = intVal > 1000000000000 ? intVal : intVal * 1000;
      dt = DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  } else if (raw is String) {
    if (raw.trim().isEmpty) return null;
    dt = DateTime.tryParse(raw);
  }

  if (dt == null) return null;

  final utc = dt.toUtc();
  if (utc.isBefore(kMinValidTimestamp) || !utc.isBefore(kMaxValidTimestamp)) {
    return null;
  }

  return dt;
}

class SolarData {
  final DateTime time;
  // Takılı olmayan veya okunamayan sensörün değeri null'dır (0 değil).
  final double? ortamSicaklik;
  final double? ortamNem;
  final double? panelSicaklik;
  final double akim;
  final double gerilim;
  final double? isinim;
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
        if (ortamSicaklik != null) 'ortam_sicaklik': ortamSicaklik,
        if (ortamNem != null) 'ortam_nem': ortamNem,
        if (panelSicaklik != null) 'panel_sicaklik': panelSicaklik,
        'akim': akim,
        'gerilim': gerilim,
        if (isinim != null) 'isinim': isinim,
        if (rawGuc != null) 'uretim': rawGuc,
      };

  /// Sayısal alanları güvenle double'a dönüştürür.
  /// num, int, double ya da virgüllü/noktalı String gelse dahi num.tryParse ile çökmeden parse eder.
  static double _parseSafeDouble(dynamic value, [double defaultValue = 0.0]) =>
      _parseOptional(value) ?? defaultValue;

  /// [_parseSafeDouble] gibi; değer yoksa veya okunamıyorsa null döner.
  static double? _parseOptional(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim().replaceAll(',', '.'));
    return null;
  }

  /// Farklı sensör veya veritabanı sürümlerinden gelebilecek ışınım/isima anahtarlarını ayıklar.
  static double? _extractIsinim(Map<String, dynamic> json) {
    final dynamic rawValue = json['isinim'] ??
        json['isima'] ??
        json['ışınım'] ??
        json['Işınım'] ??
        json['isinim_uretim'] ??
        json['irradiance'];
    return _parseOptional(rawValue);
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

  /// JSON haritasından güvenli bir şekilde [SolarData] nesnesi ayrıştırır.
  ///
  /// Zaman damgası (`zaman_damgasi`) eksik, null, bozuk veya [kMinValidTimestamp] - [kMaxValidTimestamp]
  /// aralığı dışındaysa `null` döner.
  static SolarData? fromJsonOrNull(Map<String, dynamic>? json) {
    if (json == null) return null;
    final parsedTime = parseZdToDateTime(json['zaman_damgasi']);
    if (parsedTime == null) return null;

    try {
      return SolarData(
        time: parsedTime,
        ortamSicaklik: _parseOptional(json['ortam_sicaklik']),
        ortamNem: _parseOptional(json['ortam_nem']),
        panelSicaklik: _parseOptional(json['panel_sicaklik']),
        akim: _parseSafeDouble(json['akim']),
        gerilim: _parseSafeDouble(json['gerilim']),
        isinim: _extractIsinim(json),
        rawGuc: _extractRawGuc(json),
      );
    } catch (e) {
      debugPrint('SolarData.fromJsonOrNull parse error: $e');
      return null;
    }
  }

  /// Yalnızca testler/legacy için; lib kodunda [fromJsonOrNull] kullanın.
  @Deprecated('Lib kodunda fromJson yerine SolarData.fromJsonOrNull kullanın.')
  factory SolarData.fromJson(Map<String, dynamic> json) {
    final DateTime? parsedTime = parseZdToDateTime(json['zaman_damgasi']);

    return SolarData(
      time: parsedTime ?? kMinValidTimestamp,
      ortamSicaklik: _parseOptional(json['ortam_sicaklik']),
      ortamNem: _parseOptional(json['ortam_nem']),
      panelSicaklik: _parseOptional(json['panel_sicaklik']),
      akim: _parseSafeDouble(json['akim']),
      gerilim: _parseSafeDouble(json['gerilim']),
      isinim: _extractIsinim(json),
      rawGuc: _extractRawGuc(json),
    );
  }
}
