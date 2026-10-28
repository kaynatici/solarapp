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

/// Veri kesintisi / boşluk (gap) tespit çarpanı (ölçüm aralığının 2.5 katı).
const double kGapThresholdMultiplier = 2.5;

/// Veri akışında gecikme / bayat veri kabul eşiği (ölçüm aralığının 1.5 katı = 15 dk).
const int kDataDelayThresholdMinutes = (kMeasurementIntervalMinutes * 3) ~/ 2;
const Duration kDataDelayThreshold = Duration(minutes: kDataDelayThresholdMinutes);

/// Gece modu / gün batımı zamanlama sabitleri
/// Son ölçümün beklendiği akşam referans saati (17:00).
const int kEveningCutoffHour = 17;

/// Gece modunun başlangıç saati (18:00).
const int kNightStartHour = 18;

/// Gece modunun bitiş / gündüz modunun başlangıç saati (07:00).
const int kNightEndHour = 7;

/// Gece moduna geçiş için gereken minimum kesinti süresi (25 dk).
const int kNightDelayThresholdMinutes = 25;

/// Verilen [now] zamanına göre en son tamamlanmış/beklenen akşam 17:00 (kEveningCutoffHour) zamanını döndürür.
/// Gece yarısından önce (18:00 - 23:59) bugünün 17:00'si;
/// Gece yarısından sonra (00:00 - 17:59) dünün 17:00'sidir.
DateTime getRecentEveningCutoff(DateTime now) {
  if (now.hour >= kNightStartHour) {
    return DateTime(now.year, now.month, now.day, kEveningCutoffHour, 0);
  } else {
    final yesterday = now.subtract(const Duration(days: 1));
    return DateTime(yesterday.year, yesterday.month, yesterday.day, kEveningCutoffHour, 0);
  }
}

/// Sistemin normal gece modunda (invertör kapalı / üretim yok) olup olmadığını belirler.
///
/// Şartlar:
/// 1. [lastData] null olmamalı.
/// 2. [now] saati 18:00 - 07:00 aralığında olmalı (kNightStartHour .. kNightEndHour).
/// 3. Son ölçüm ([lastData]) gün batımı referansından (17:00) sonra alınmış olmalı.
/// 4. Son ölçüm üzerinden en az 25 dakika (kNightDelayThresholdMinutes) geçmiş olmalı.
bool isNightMode(DateTime? lastData, DateTime now) {
  if (lastData == null) return false;

  final bool isNightHours = now.hour >= kNightStartHour || now.hour < kNightEndHour;
  if (!isNightHours) return false;

  final DateTime cutoff = getRecentEveningCutoff(now);
  final bool lastDataAfterCutoff = !lastData.isBefore(cutoff);
  final bool delayOverThreshold = now.difference(lastData).inMinutes >= kNightDelayThresholdMinutes;

  return lastDataAfterCutoff && delayOverThreshold;
}

/// Veri akışının gecikip gecikmediğini / bayat olup olmadığını belirler.
///
/// Kurallar:
/// 1. [lastData] null ise veri yoktur -> `true` (bayat).
/// 2. Eğer sistem normal gece modundaysa ([isNightMode] == true) -> `false` (bayat değil, normal gün batımı).
/// 3. Gece saatlerinde (18:00 - 07:00) ancak son veri 17:00'den önce kesildiyse
///    (invertör gündüz saatinde anormal durmuş) -> `true` (bayat).
/// 4. Gündüz saatlerinde (07:00 - 18:00):
///    Son ölçüm üzerinden [kDataDelayThresholdMinutes] (15 dk) veya daha fazla geçtiyse -> `true` (bayat).
///    15 dakikadan az geçtiyse -> `false` (taze).
bool isDataStale(DateTime? lastData, DateTime now) {
  if (lastData == null) return true;

  if (isNightMode(lastData, now)) {
    return false;
  }

  final bool isNightHours = now.hour >= kNightStartHour || now.hour < kNightEndHour;
  if (isNightHours) {
    final DateTime cutoff = getRecentEveningCutoff(now);
    final bool lastDataAfterCutoff = !lastData.isBefore(cutoff);
    // Gece saatlerinde son veri 17:00'den sonraysa kesinti normal gün batımıdır, bayat değildir.
    if (lastDataAfterCutoff) {
      return false;
    }
    // Son veri 17:00'den önce kesildiyse (gündüz arızası), bayattır.
    return true;
  }

  // Gündüz saatleri (07:00 - 18:00): 15 dk eşiği
  final int delayMin = now.difference(lastData).inMinutes;
  return delayMin >= kDataDelayThresholdMinutes;
}

class ReportType {
  static const String aylik = 'Aylık';
  static const String mevsimlik = 'Mevsimlik';
  static const String yillik = 'Yıllık';
  static const List<String> values = [aylik, mevsimlik, yillik];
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
