import 'dart:math' as math;

import 'solar_data.dart' show parseZdToDateTime;

/// Saatlik özet ve "beklenen üretim" hesapları (saf fonksiyonlar).
///
/// Beklenen güç donanımdan bağımsız olarak panelin kendi verisinden öğrenilir:
///
///   G_etkin   = ışınım × (1 + γ · (panelSıcaklığı − 25))      γ = −0,004 /°C
///   beklenenW = a · (G_etkin / 1000) ^ b
///
/// a ve b, panelin ilk günlerindeki saatlik verilerden log-log en küçük kareler
/// ile bir kez bulunur ve sabit kalır (yeniden hesaplansaydı yavaş gelişen
/// kirlenmeyi "öğrenip" gizlerdi). Panel temizlendikten veya donanım
/// değiştikten sonra kalibrasyon sıfırlanabilir.
///
/// b, ışınım sensörünün birimi/yeri ve yük tipi (ör. sabit direnç) yüzünden
/// güç ile ışınım arasındaki doğrusal olmayan ilişkiyi kendiliğinden karşılar.
class ExpectedModel {
  static const double sicaklikKatsayisi = -0.004;

  // Kalibrasyon
  static const int minSaat = 20;
  static const int gunPenceresi = 14;
  static const double kalibrasyonMinIsinim = 150;
  static const int minKayit = 3;
  static const double aykiriLog = -0.3; // ilk uyumdan ~%26 düşük saatler ikinci uyumda atılır
  static const double bMin = 0.5;
  static const double bMax = 2.5;

  // Verim uyarısı
  static const double oranEsigi = 0.7;
  static const int ardisikSaat = 3;
  static const double uyariMinIsinim = 200;
}

double? _num(Object? v) {
  if (v is num) return v.isFinite ? v.toDouble() : null;
  if (v is String) return double.tryParse(v.replaceAll(',', '.'));
  return null;
}

/// Bir saatin ölçüm özeti (`paneller/{id}/saatlik/{YYYY-MM-DDTHH}`).
class HourSummary {
  /// Saatin başlangıcı (UTC).
  final DateTime start;
  final int kayit;
  final double? ortGuc;
  final double? ortIsinim;
  final double? ortPanelSic;
  final double? ortOrtamSic;
  final double? ortNem;

  HourSummary({
    required DateTime start,
    required this.kayit,
    this.ortGuc,
    this.ortIsinim,
    this.ortPanelSic,
    this.ortOrtamSic,
    this.ortNem,
  }) : start = start.toUtc();

  /// Saatin ortalama gücü × 1 saat.
  double? get enerjiKwh => ortGuc == null ? null : math.max(0, ortGuc!) / 1000;

  static DateTime hourStartOf(DateTime t) {
    final u = t.toUtc();
    return DateTime.utc(u.year, u.month, u.day, u.hour);
  }

  /// Belge kimliği: UTC saat, ör. 2026-12-03T09.
  static String keyFor(DateTime start) {
    final u = start.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}-${two(u.month)}-${two(u.day)}T${two(u.hour)}';
  }

  String get key => keyFor(start);

  /// Firestore'a yazılacak alanlar (zaman damgası çağıran tarafından eklenir).
  Map<String, dynamic> toMap() => {
        'kayit': kayit,
        if (ortGuc != null) 'ortGuc': ortGuc,
        if (ortIsinim != null) 'ortIsinim': ortIsinim,
        if (ortPanelSic != null) 'ortPanelSic': ortPanelSic,
        if (ortOrtamSic != null) 'ortOrtamSic': ortOrtamSic,
        if (ortNem != null) 'ortNem': ortNem,
        if (enerjiKwh != null) 'enerji_kwh': enerjiKwh,
      };

  static HourSummary? fromJson(Map<String, dynamic> json) {
    final t = parseZdToDateTime(json['zaman_damgasi']);
    if (t == null) return null;
    return HourSummary(
      start: hourStartOf(t),
      kayit: (_num(json['kayit']) ?? 0).toInt(),
      ortGuc: _num(json['ortGuc']),
      ortIsinim: _num(json['ortIsinim']),
      ortPanelSic: _num(json['ortPanelSic']),
      ortOrtamSic: _num(json['ortOrtamSic']),
      ortNem: _num(json['ortNem']),
    );
  }

  /// Ham ölçümleri (dakikalik belgeleri) UTC saatlerine göre özetler; saate göre sıralı döner.
  static List<HourSummary> summarize(Iterable<Map<String, dynamic>> rawDocs) {
    final groups = <DateTime, List<Map<String, dynamic>>>{};
    for (final d in rawDocs) {
      final t = parseZdToDateTime(d['zaman_damgasi']);
      if (t == null) continue;
      groups.putIfAbsent(hourStartOf(t), () => []).add(d);
    }
    double? avg(List<Map<String, dynamic>> docs, String key) {
      double total = 0;
      int n = 0;
      for (final d in docs) {
        final v = _num(d[key]);
        if (v != null) {
          total += v;
          n++;
        }
      }
      return n == 0 ? null : total / n;
    }

    final keys = groups.keys.toList()..sort();
    return [
      for (final k in keys)
        HourSummary(
          start: k,
          kayit: groups[k]!.length,
          ortGuc: avg(groups[k]!, 'guc'),
          ortIsinim: avg(groups[k]!, 'isinim'),
          ortPanelSic: avg(groups[k]!, 'panel_sicaklik'),
          ortOrtamSic: avg(groups[k]!, 'ortam_sicaklik'),
          ortNem: avg(groups[k]!, 'ortam_nem'),
        ),
    ];
  }
}

/// `paneller/{id}.kalibrasyon`
class Calibration {
  final double a;
  final double b;
  final int n;
  final double r2;

  const Calibration({required this.a, required this.b, this.n = 0, this.r2 = 0});

  static Calibration? fromJson(Object? json) {
    if (json is! Map) return null;
    final a = _num(json['a']);
    final b = _num(json['b']);
    if (a == null || b == null) return null;
    return Calibration(a: a, b: b, n: (_num(json['n']) ?? 0).toInt(), r2: _num(json['r2']) ?? 0);
  }

  Map<String, dynamic> toJson() => {'a': a, 'b': b, 'n': n, 'r2': r2};
}

double effectiveIrradiance(double isinim, double? panelSic) {
  final carpan = panelSic == null ? 1.0 : 1 + ExpectedModel.sicaklikKatsayisi * (panelSic - 25);
  return isinim * carpan;
}

/// Beklenen ortalama güç (W); kalibrasyon veya ışınım yoksa null.
double? expectedPower(HourSummary h, Calibration? c) {
  final g = h.ortIsinim;
  if (g == null || c == null) return null;
  final ge = effectiveIrradiance(g, h.ortPanelSic);
  if (ge <= 0) return 0;
  return c.a * math.pow(ge / 1000, c.b).toDouble();
}

bool _eligible(HourSummary s) =>
    s.kayit >= ExpectedModel.minKayit &&
    s.ortIsinim != null &&
    s.ortIsinim! >= ExpectedModel.kalibrasyonMinIsinim &&
    s.ortGuc != null &&
    s.ortGuc! > 0;

/// Kalibrasyon için kaç uygun (güneşli, yeterli kayıtlı) saat toplandığı.
int eligibleHourCount(Iterable<HourSummary> hours) => hours.where(_eligible).length;

class _Point {
  final double x, y;
  const _Point(this.x, this.y);
}

({double loga, double b}) _logFit(List<_Point> pts) {
  final n = pts.length;
  final mx = pts.fold<double>(0, (t, p) => t + p.x) / n;
  final my = pts.fold<double>(0, (t, p) => t + p.y) / n;
  double sxx = 0, sxy = 0;
  for (final p in pts) {
    sxx += (p.x - mx) * (p.x - mx);
    sxy += (p.x - mx) * (p.y - my);
  }
  // Işınım neredeyse sabitse eğim belirsizdir: doğrusal ilişki (b=1) varsayılır
  final b = (sxx > 1e-6 ? sxy / sxx : 1.0).clamp(ExpectedModel.bMin, ExpectedModel.bMax).toDouble();
  return (loga: my - b * mx, b: b);
}

/// Saatlik özetlerden kalibrasyon katsayılarını bulur; yeterli veri yoksa null.
Calibration? fitCalibration(Iterable<HourSummary> hours) {
  final uygun = hours.where(_eligible).toList();
  if (uygun.length < ExpectedModel.minSaat) return null;
  var pts = [
    for (final s in uygun)
      _Point(math.log(effectiveIrradiance(s.ortIsinim!, s.ortPanelSic) / 1000), math.log(s.ortGuc!)),
  ].where((p) => p.x.isFinite && p.y.isFinite).toList();
  if (pts.length < ExpectedModel.minSaat) return null;

  var fit = _logFit(pts);
  final clean = pts.where((p) => p.y - (fit.loga + fit.b * p.x) >= ExpectedModel.aykiriLog).toList();
  if (clean.length >= ExpectedModel.minSaat) {
    pts = clean;
    fit = _logFit(pts);
  }
  final my = pts.fold<double>(0, (t, p) => t + p.y) / pts.length;
  double ssRes = 0, ssTot = 0;
  for (final p in pts) {
    final r = p.y - (fit.loga + fit.b * p.x);
    ssRes += r * r;
    ssTot += (p.y - my) * (p.y - my);
  }
  return Calibration(
    a: math.exp(fit.loga),
    b: fit.b,
    n: pts.length,
    r2: ssTot > 0 ? 1 - ssRes / ssTot : 0,
  );
}
