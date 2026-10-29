import '../models/solar_data.dart';
import '../services/solar_repository.dart';

/// Varsayılan yuvarlama yönü: zaman damgasının doğrudan düştüğü saat (saatin başı).
/// Belgenin saatin sonunu (ör. 14:00'ın 13:00-14:00 aralığını) temsil ettiği
/// kesinleşirse [kDefaultHourlyBucketEndOfHour] true yapılabilir.
const bool kDefaultHourlyBucketEndOfHour = false;

/// Bir [DateTime] değerini saat başına yuvarlayarak saat kovasını (bucket) döndürür.
///
/// [endOfHour] true ise, tam saat başı olan değerler (ör. 14:00:00.000) bir önceki
/// saatin bitişi kabul edilerek bir önceki saate (13:00) yuvarlanır.
/// Varsayılan olarak [endOfHour] false olup, zaman damgasının düştüğü saat (14:xx -> 14:00) alınır.
DateTime hourBucketOf(DateTime time, {bool endOfHour = kDefaultHourlyBucketEndOfHour}) {
  if (endOfHour) {
    final adjusted = time.subtract(const Duration(milliseconds: 1));
    return DateTime(adjusted.year, adjusted.month, adjusted.day, adjusted.hour);
  }
  return DateTime(time.year, time.month, time.day, time.hour);
}

/// Belirli bir [now] anı için saatlik üretilen enerji değerini (kWh) belirler.
///
/// Kurallar:
/// 1. [docBucket] geçerli saat kovası ile aynıysa [docValue] döner.
/// 2. Değilse [history] içerisinden geçerli saat kovasına ait kayıtlar filtrelenip
///    [SolarRepository.calculateSummaryEnergy] ile hesaplanır.
/// 3. Geçerli saatte kayıt yoksa `null` döner (0.0 değil).
///
/// [now] parametresi zorunludur; fonksiyon doğrudan `DateTime.now()` okumaz (saf fonksiyondur).
double? resolveHourlyEnergy({
  double? docValue,
  DateTime? docBucket,
  required List<SolarData?> history,
  required DateTime now,
  bool endOfHour = kDefaultHourlyBucketEndOfHour,
}) {
  final nowBucket = hourBucketOf(now, endOfHour: false);

  if (docValue != null && docBucket != null) {
    final normalizedDocBucket = hourBucketOf(docBucket, endOfHour: endOfHour);
    if (normalizedDocBucket == nowBucket) {
      return docValue;
    }
  }

  // Saatlik belge geçerli saatin değil veya yok; history'den geçerli saatin kayıtları alınır
  final currentHourData = history.where((d) {
    if (d == null) return false;
    return hourBucketOf(d.time, endOfHour: false) == nowBucket;
  }).toList();

  if (currentHourData.isNotEmpty) {
    final summary = SolarRepository.calculateSummaryEnergy(
      currentHourData.map((d) => d!.toJson()),
    );
    final totalEnergy = summary['totalEnergy'];
    if (totalEnergy != null) {
      return (totalEnergy as num).toDouble();
    }
  }

  return null;
}
