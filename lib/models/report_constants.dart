import 'dart:math' as math;
import 'package:solar_app/models/solar_data.dart';

/// Sensör/ölçüm kayıt sıklığı (fiziksel donanım 10 dakikada bir veri üretir).
const int kMeasurementIntervalMinutes = 10;
const double kMeasurementIntervalMinutesDouble = 10.0;
const Duration kMeasurementInterval = Duration(minutes: kMeasurementIntervalMinutes);

/// 1 saatteki ölçüm/blok sayısı (60 ~/ kMeasurementIntervalMinutes = 6).
const int kBlocksPerHour = 60 ~/ kMeasurementIntervalMinutes;

/// 24 saatlik bir gündeki toplam ölçüm/blok sayısı (24 * 60 ~/ kMeasurementIntervalMinutes = 144).
const int kDailyBlocksCount = 24 * 60 ~/ kMeasurementIntervalMinutes;

/// 24 saatlik veri sorgusu için güvenlik paylı maksimum kayıt limiti (2 * kDailyBlocksCount = 288).
const int kDailyLimitCount = 2 * kDailyBlocksCount;

/// Birim elektrik üretim fiyatı (TL/kWh).
const double kBirimFiyat = 2.5;

/// Raporlama için maksimum okunabilecek kayıt güvenlik sınırı.
const int kMaxReportRecords = 50000;

/// İzleyici rolünün hesaplayabileceği rapor dönemi ve dışa aktarabileceği Excel
/// aralığı en fazla bu kadar takvim ayıdır. İzleyici günlük özet kaydetmediğinden
/// özeti olmayan günler her raporda ham veriden okunur: 3 ay, 10 dakikalık ölçümle
/// ≈ 13.250, 1 dakikalık ölçümle ≈ 132.500 okuma eder (Spark planı: günde 50.000).
/// Sınır ay cinsindendir; kotayı yalnızca 10 dakikalık ölçümde ve tek bir hesap için
/// korur (sonuç önbelleğe alınmaz, her hesap aynı okumaları tekrarlar; bkz. README).
const int kIzleyiciMaxRaporAy = 3;

/// Geçmiş sekmesinde bir gün için okunacak en fazla ölçüm (10 sn aralıkla bir gün 8.640 ölçüm).
const int kHistoryMaxRecords = 10000;

/// Veri kesintisi / boşluk (gap) tespit çarpanı (ölçüm aralığının 2.5 katı).
const double kGapThresholdMultiplier = 2.5;

/// Veri akışında gecikme / bayat veri kabul eşiği (ölçüm aralığının 1.5 katı = 15 dk).
const int kDataDelayThresholdMinutes = (kMeasurementIntervalMinutes * 3) ~/ 2;
const Duration kDataDelayThreshold = Duration(minutes: kDataDelayThresholdMinutes);

/// Panelin bulunduğu konum koordinatları (Kahramanmaraş, Onikişubat).
const double kPanelLatitude = 37.5778;
const double kPanelLongitude = 36.9236;

/// Panel sahasının yerel saat farkı (Türkiye: yıl boyu UTC+3, yaz saati yok).
///
/// Gün doğumu/batımı hesaplarında "hangi gün" sorusu cihazın saat dilimine göre
/// DEĞİL, bu sabit fark ile sahanın yerel takvimine göre cevaplanır. Böylece
/// telefon farklı bir saat diliminde olsa bile gece modu / gecikme uyarıları
/// doğru çalışır.
const Duration kPanelUtcOffset = Duration(hours: 3);

/// [instant] anının panel sahasındaki duvar saati karşılığı (alanları saha
/// saatini gösteren bir UTC [DateTime] döner; yalnızca yıl/ay/gün/saat okumak içindir).
DateTime panelWallClock(DateTime instant) => instant.toUtc().add(kPanelUtcOffset);

/// Gece moduna geçiş zaman marjı (gün doğumu öncesi / gün batımı sonrası 30 dk).
const int kNightTransitionMinutes = 30;

/// Gece moduna geçiş için gereken minimum kesinti süresi (25 dk).
const int kNightDelayThresholdMinutes = 25;

/// Düşük ışınım eşiği (W/m²). Gün batımı öncesi normal invertör kapanışını tespit etmek için kullanılır.
const double kLowIrradianceWm2 = 50.0;

/// Sabah gün doğumu sonrası normal başlama tolerans süresi (dakika).
/// Gün doğumu gerçekleştikten sonra inverterin ışınım eşiğine ulaşıp devreye girmesi için tanınan süre.
const int kMorningGraceMinutes = 60;

/// Geçerli mutlak zaman damgası sınırları (2020-01-01T00:00:00Z <= t < 2100-01-01T00:00:00Z).
final DateTime kMinValidTimestamp = DateTime.utc(2020, 1, 1);
final DateTime kMaxValidTimestamp = DateTime.utc(2100, 1, 1);

/// Canlı akışta cihaz saatinin ileri olmasından kaynaklanan sapma toleransı (1 saat).
const Duration kFutureSkewTolerance = Duration(hours: 1);

double _degToRad(double deg) => deg * math.pi / 180.0;
double _radToDeg(double rad) => rad * 180.0 / math.pi;

double _calcJulianDay(int year, int month, int day) {
  int y = year;
  int m = month;
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = (y / 100).floor();
  final b = 2 - a + (a / 4).floor();
  return (365.25 * (y + 4716)).floor() + (30.6001 * (m + 1)).floor() + day + b - 1524.5;
}

double _calcTimeJulianCent(double jd) => (jd - 2451545.0) / 36525.0;

double _calcGeomMeanLongSun(double t) {
  double l0 = 280.46646 + t * (36000.76983 + t * 0.0003032);
  l0 = l0 % 360.0;
  if (l0 < 0) l0 += 360.0;
  return l0;
}

double _calcGeomMeanAnomSun(double t) {
  return 357.52911 + t * (35999.05029 - 0.0001537 * t);
}

double _calcEccentricityEarthOrbit(double t) {
  return 0.016708634 - t * (0.000042037 + 0.0000001267 * t);
}

double _calcSunEqOfCenter(double t, double m) {
  final mRad = _degToRad(m);
  return math.sin(mRad) * (1.914602 - t * (0.004817 + 0.000014 * t)) +
      math.sin(2.0 * mRad) * (0.019993 - 0.000101 * t) +
      math.sin(3.0 * mRad) * 0.000289;
}

double _calcSunTrueLong(double l0, double c) => l0 + c;

double _calcSunApparentLong(double t, double trueLong) {
  final omega = 125.04 - 1934.136 * t;
  return trueLong - 0.00569 - 0.00478 * math.sin(_degToRad(omega));
}

double _calcSunDeclination(double t, double apparentLong) {
  final obliq = 23.439291 - t * (0.0130042 + t * (0.00000016 - t * 0.000000504));
  final sinDec = math.sin(_degToRad(obliq)) * math.sin(_degToRad(apparentLong));
  return _radToDeg(math.asin(sinDec));
}

double _calcEquationOfTime(double t, double l0) {
  final obliq = 23.439291 - t * (0.0130042 + t * (0.00000016 - t * 0.000000504));
  final e = _calcEccentricityEarthOrbit(t);
  final m = _calcGeomMeanAnomSun(t);

  final y = math.tan(_degToRad(obliq / 2.0));
  final y2 = y * y;

  final sin2l0 = math.sin(2.0 * _degToRad(l0));
  final sinM = math.sin(_degToRad(m));
  final cos2l0 = math.cos(2.0 * _degToRad(l0));
  final sin4l0 = math.sin(4.0 * _degToRad(l0));
  final sin2M = math.sin(2.0 * _degToRad(m));

  final eTime = y2 * sin2l0 -
      2.0 * e * sinM +
      4.0 * e * y2 * sinM * cos2l0 -
      0.5 * y2 * y2 * sin4l0 -
      1.25 * e * e * sin2M;
  return _radToDeg(eTime) * 4.0;
}

Map<String, double> _calculateSunriseSunsetUtcMinutes(
    int year, int month, int day, double lat, double lon) {
  final jdBase = _calcJulianDay(year, month, day);
  final tBase = _calcTimeJulianCent(jdBase);
  final l0Base = _calcGeomMeanLongSun(tBase);
  final eqTimeBase = _calcEquationOfTime(tBase, l0Base);

  final solarNoonMinutes = 720.0 - (4.0 * lon) - eqTimeBase;

  final solarNoonJd = jdBase + solarNoonMinutes / 1440.0;
  final tNoon = _calcTimeJulianCent(solarNoonJd);
  final l0 = _calcGeomMeanLongSun(tNoon);
  final mAnom = _calcGeomMeanAnomSun(tNoon);
  final c = _calcSunEqOfCenter(tNoon, mAnom);
  final trueLong = _calcSunTrueLong(l0, c);
  final appLong = _calcSunApparentLong(tNoon, trueLong);
  final solarDec = _calcSunDeclination(tNoon, appLong);
  final eqTime = _calcEquationOfTime(tNoon, l0);

  const zenith = 90.83333;
  final latRad = _degToRad(lat);
  final decRad = _degToRad(solarDec);

  final cosHourAngle = (math.cos(_degToRad(zenith)) - math.sin(latRad) * math.sin(decRad)) /
      (math.cos(latRad) * math.cos(decRad));

  if (cosHourAngle > 1.0 || cosHourAngle < -1.0) {
    return {'sunrise': double.nan, 'sunset': double.nan};
  }

  final hourAngle = _radToDeg(math.acos(cosHourAngle));
  final deltaMinutes = 4.0 * hourAngle;

  final riseMinutesUtc = 720.0 - (4.0 * lon) - eqTime - deltaMinutes;
  final setMinutesUtc = 720.0 - (4.0 * lon) - eqTime + deltaMinutes;

  return {'sunrise': riseMinutesUtc, 'sunset': setMinutesUtc};
}

/// Verilen [date] tarihi için güneş doğuş saatini hesaplar.
/// Gün, [date] anının panel sahasındaki takvim günüdür ([panelWallClock]).
/// Sonuç cihazın yerel saatine çevrilmiş mutlak bir andır.
DateTime sunrise(DateTime date, {double latitude = kPanelLatitude, double longitude = kPanelLongitude}) {
  final day = panelWallClock(date);
  final res = _calculateSunriseSunsetUtcMinutes(day.year, day.month, day.day, latitude, longitude);
  final riseMinutes = res['sunrise']!;
  final utcMidnight = DateTime.utc(day.year, day.month, day.day);
  final riseUtc = utcMidnight.add(Duration(milliseconds: (riseMinutes * 60000).round()));
  return riseUtc.toLocal();
}

/// Verilen [date] tarihi için güneş batış saatini hesaplar.
/// Gün, [date] anının panel sahasındaki takvim günüdür ([panelWallClock]).
/// Sonuç cihazın yerel saatine çevrilmiş mutlak bir andır.
DateTime sunset(DateTime date, {double latitude = kPanelLatitude, double longitude = kPanelLongitude}) {
  final day = panelWallClock(date);
  final res = _calculateSunriseSunsetUtcMinutes(day.year, day.month, day.day, latitude, longitude);
  final setMinutes = res['sunset']!;
  final utcMidnight = DateTime.utc(day.year, day.month, day.day);
  final setUtc = utcMidnight.add(Duration(milliseconds: (setMinutes * 60000).round()));
  return setUtc.toLocal();
}

/// Verilen [now] anının fiziksel gece vaktinde olup olmadığını belirler.
///
/// Kural: Gün doğumundan 30 dakika öncesi ile gün batımından 30 dakika sonrası
/// arasındaki aralık gündüz (aktif üretim dönemi), bu aralığın dışı gecedir.
bool isNightTime(DateTime now, {double latitude = kPanelLatitude, double longitude = kPanelLongitude}) {
  final todaySunrise = sunrise(now, latitude: latitude, longitude: longitude);
  final todaySunset = sunset(now, latitude: latitude, longitude: longitude);
  final morningNightEnd = todaySunrise.subtract(const Duration(minutes: kNightTransitionMinutes));
  final eveningNightStart = todaySunset.add(const Duration(minutes: kNightTransitionMinutes));

  return now.isBefore(morningNightEnd) || now.isAfter(eveningNightStart);
}

/// Bilinen kör nokta: Son 90 dk içinde düşük ışınımlı kayıttan sonra bağlantı kesilirse
/// uyarı sabaha kadar bastırılır; inverter kapanışı ile bağlantı kaybı ayırt edilemez.
///
/// Verilen [lastData] ölçümünün normal bir gün sonu / gün batımı kapanışı olup olmadığını belirler.
///
/// Şartlar:
/// 1. [lastData] null olmamalı.
/// 2. [lastData] ilgili günün gün batımından en çok [kNightTransitionMinutes] * 3 (90 dk) önce gerçekleşmiş olmalı
///    ve gün batımı sonrası gece başlangıcına (gün batımı + 30 dk) kadar olan sürede alınmış olmalı.
/// 3. Son kaydın ışınımı [kLowIrradianceWm2] (50 W/m²) veya altında olmalı.
bool isNormalSunsetShutdown(
  SolarData? lastData, {
  double latitude = kPanelLatitude,
  double longitude = kPanelLongitude,
}) {
  if (lastData == null) return false;

  final DateTime sunsetTime = sunset(lastData.time, latitude: latitude, longitude: longitude);
  final DateTime earliestShutdown = sunsetTime.subtract(
    const Duration(minutes: kNightTransitionMinutes * 3),
  );
  final DateTime latestShutdown = sunsetTime.add(
    const Duration(minutes: kNightTransitionMinutes),
  );

  final bool inShutdownWindow = !lastData.time.isBefore(earliestShutdown) &&
      !lastData.time.isAfter(latestShutdown);
  final bool isLowIrradiance = (lastData.isinim ?? 0) <= kLowIrradianceWm2;

  return inShutdownWindow && isLowIrradiance;
}

/// Verilen [now] zamanına göre en son tamamlanmış gün batımı referans zamanını döndürür.
///
/// Gece yarısından önce veya akşam saatlerinde bugünün gün batımından 90 dk öncesi;
/// Gece yarısından sonra sabah gün doğumundan önce ise dünün gün batımından 90 dk öncesidir.
DateTime getRecentEveningCutoff(DateTime now, {double latitude = kPanelLatitude, double longitude = kPanelLongitude}) {
  final todaySunrise = sunrise(now, latitude: latitude, longitude: longitude);
  final morningNightEnd = todaySunrise.subtract(const Duration(minutes: kNightTransitionMinutes));

  final DateTime recentSunset = now.isBefore(morningNightEnd)
      ? sunset(now.subtract(const Duration(days: 1)), latitude: latitude, longitude: longitude)
      : sunset(now, latitude: latitude, longitude: longitude);

  return recentSunset.subtract(const Duration(minutes: kNightTransitionMinutes * 3));
}

/// Sistemin normal gece modunda (invertör kapalı / üretim yok) olup olmadığını belirler.
///
/// Şartlar:
/// 1. [lastData] null olmamalı.
/// 2. [now] saati fiziksel gece vaktinde olmalı (gün batımı + 30 dk sonrasından gün doğumu - 30 dk öncesine kadar).
/// 3. Son ölçüm ([lastData]) normal bir gün sonu kapanışı ([isNormalSunsetShutdown]) olmalı.
/// 4. Son ölçüm üzerinden en az 25 dakika ([kNightDelayThresholdMinutes]) geçmiş olmalı.
/// 5. Son ölçümün ertesi sabah tolerans süresi ([kMorningGraceMinutes]) henüz aşılmamış olmalı.
bool isNightMode(
  SolarData? lastData,
  DateTime now, {
  double latitude = kPanelLatitude,
  double longitude = kPanelLongitude,
}) {
  if (lastData == null) return false;

  final bool isNight = isNightTime(now, latitude: latitude, longitude: longitude);
  if (!isNight) return false;

  if (isNormalSunsetShutdown(lastData, latitude: latitude, longitude: longitude)) {
    // Kapanış akşam olduğundan +24 saat, saha takviminde her zaman ertesi güne düşer.
    final DateTime nextDay = lastData.time.add(const Duration(days: 1));
    final DateTime nextSunrise = sunrise(nextDay, latitude: latitude, longitude: longitude);
    final DateTime morningGraceExpiry = nextSunrise.add(
      const Duration(minutes: kMorningGraceMinutes),
    );

    final bool notExpired = !now.isBefore(lastData.time) && now.isBefore(morningGraceExpiry);
    final bool delayOverThreshold = now.difference(lastData.time).inMinutes >= kNightDelayThresholdMinutes;
    return notExpired && delayOverThreshold;
  }

  // Normal kapanış değilse (öğlen veya yüksek ışınımlı gündüz arızası), gece olsa dahi gece modu sayılmaz
  return false;
}

/// Veri akışının gecikip gecikmediğini / bayat olup olmadığını belirler.
///
/// Kurallar:
/// 1. [lastData] null ise veri yoktur -> 	rue (bayat).
/// 2. Son ölçüm üzerinden [kDataDelayThresholdMinutes] (15 dk) geçmemişse -> alse (taze veri).
/// 3. Normal gün sonu kapanışı istisnası:
///    Eğer [lastData] normal bir gün sonu kapanışı ([isNormalSunsetShutdown] == true) ise,
///    kapanış anından ertesi sabahın tolerans süresi ([kMorningGraceMinutes] = 60 dk) sonuna kadar
///    akşam alacakaranlığı, gece ve sabah başlangıcında bayat uyarısı VERİLMEZ -> alse.
/// 4. Eğer sistem normal gece modundaysa ([isNightMode] == true) -> alse (bayat değil).
/// 5. Gece vaktinde ancak normal kapanış değilse (gündüz/yüksek ışınımlı arıza) -> 	rue (bayat).
/// 6. Gündüz saatlerinde: 15 dakika veya daha fazla gecikme bayat kabul edilir -> 	rue.
bool isDataStale(
  SolarData? lastData,
  DateTime now, {
  double latitude = kPanelLatitude,
  double longitude = kPanelLongitude,
}) {
  if (lastData == null) return true;

  final int delayMin = now.difference(lastData.time).inMinutes;

  // 1. Taze veri kontrolü: Son 15 dk içinde yeni ölçüm geldiyse tazedir
  if (delayMin < kDataDelayThresholdMinutes) {
    return false;
  }

  // 2. Normal gün sonu kapanışı istisnası:
  // Kapanış anından ertesi sabahın tolerans süresine (sunrise + 60 dk) kadar akşam aralığı,
  // gece ve sabah başlangıcında bayat uyarısı bastırılır.
  if (isNormalSunsetShutdown(lastData, latitude: latitude, longitude: longitude)) {
    // Kapanış akşam olduğundan +24 saat, saha takviminde her zaman ertesi güne düşer.
    final DateTime nextDay = lastData.time.add(const Duration(days: 1));
    final DateTime nextSunrise = sunrise(nextDay, latitude: latitude, longitude: longitude);
    final DateTime morningGraceExpiry = nextSunrise.add(
      const Duration(minutes: kMorningGraceMinutes),
    );

    if (!now.isBefore(lastData.time) && now.isBefore(morningGraceExpiry)) {
      return false;
    }
  }

  // 3. Normal gece modundaysa bayat değildir
  if (isNightMode(lastData, now, latitude: latitude, longitude: longitude)) {
    return false;
  }

  // 4. Gece saatlerinde ancak normal kapanış yapılmamışsa (gündüz arızası devam ediyor) -> bayat
  final bool isNight = isNightTime(now, latitude: latitude, longitude: longitude);
  if (isNight) {
    return true;
  }

  // 5. Gündüz saatlerinde: 15 dakika veya daha fazla gecikme bayattır
  return delayMin >= kDataDelayThresholdMinutes;
}

class ReportType {
  static const String aylik = 'Aylık';
  static const String mevsimlik = 'Mevsimlik';
  static const String yillik = 'Yıllık';
  static const List<String> values = [aylik, mevsimlik, yillik];

  /// Rapor türünün kapsadığı takvim ayı sayısı.
  static int monthsOf(String type) => switch (type) {
        aylik => 1,
        mevsimlik => 3,
        _ => 12,
      };

  /// [maxMonths] ay sınırına sığan türler; null ise hepsi.
  static List<String> allowed(int? maxMonths) =>
      [for (final t in values) if (maxMonths == null || monthsOf(t) <= maxMonths) t];
}

class SeasonType {
  static const String kis = 'Kış';
  static const String ilkbahar = 'İlkbahar';
  static const String yaz = 'Yaz';
  static const String sonbahar = 'Sonbahar';
  static const List<String> values = [kis, ilkbahar, yaz, sonbahar];
}

/// Yılın 12 ayı (Ocak'tan Aralık'a).
const List<String> kMonths = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];
