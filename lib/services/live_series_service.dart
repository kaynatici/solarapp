import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/panel.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';
import 'panel_paths.dart';
import 'solar_repository.dart';

/// Ham solar verileri zaman sırasına göre bellekte tutan,
/// aynı zaman damgalı verileri tekilleştiren ve pencere dışına çıkan
/// eski kayıtları atan optimize halka tampon (ring buffer).
class SolarSeriesBuffer {
  final int maxCapacity;
  final List<SolarData> _items = [];
  final Set<int> _timestampSet = {};

  /// 24 saatlik pencere 10 saniyelik ölçümlerde bile (8.640 nokta) sığar.
  SolarSeriesBuffer({this.maxCapacity = 10000});

  List<SolarData> get items => List.unmodifiable(_items);
  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;
  SolarData get first => _items.first;
  SolarData get last => _items.last;

  /// Tek bir veriyi ekler.
  /// Aynı milisaniyeye sahip veri varsa yineleneni atar/günceller.
  /// Sıralamayı korur (yeni veriler genellikle sona eklenir).
  void add(SolarData data) {
    final int epochMs = data.time.millisecondsSinceEpoch;

    // Aynı zaman damgası varsa tekilleştir
    if (_timestampSet.contains(epochMs)) {
      final existingIndex = _items.indexWhere((e) => e.time.millisecondsSinceEpoch == epochMs);
      if (existingIndex != -1) {
        _items[existingIndex] = data;
      }
      return;
    }

    _timestampSet.add(epochMs);

    // Genellikle canlı veri kronolojik olarak en sondur (O(1) ekleme)
    if (_items.isEmpty || !data.time.isBefore(_items.last.time)) {
      _items.add(data);
    } else if (data.time.isBefore(_items.first.time)) {
      _items.insert(0, data);
    } else {
      // Araya ekleme durumu (ikili arama / binary search)
      int index = _binarySearchIndex(data.time);
      _items.insert(index, data);
    }

    // Maksimum kapasite aşılırsa en eskileri at
    while (_items.length > maxCapacity) {
      final removed = _items.removeAt(0);
      _timestampSet.remove(removed.time.millisecondsSinceEpoch);
    }
  }

  /// Çoklu verileri sırayla ekler.
  void addAll(Iterable<SolarData> newItems) {
    for (final item in newItems) {
      add(item);
    }
  }

  /// Verilen [cutoff] tarihinden daha eski tüm kayıtları bellekten temizler.
  void pruneOlderThan(DateTime cutoff) {
    while (_items.isNotEmpty && _items.first.time.isBefore(cutoff)) {
      final removed = _items.removeAt(0);
      _timestampSet.remove(removed.time.millisecondsSinceEpoch);
    }
  }

  /// Tamponu tamamen sıfırlar.
  void clear() {
    _items.clear();
    _timestampSet.clear();
  }

  /// İki ardışık nokta arasında veri kesintisi (boşluk) olup olmadığını tespit eder.
  /// Varsayılan: Beklenen ölçüm aralığının (10 dk) 2.5 katı (25 dakika / 1500 saniye).
  static bool isGap(
    DateTime previous,
    DateTime next, {
    Duration expectedInterval = kMeasurementInterval,
    double thresholdMultiplier = kGapThresholdMultiplier,
  }) {
    final int thresholdMs = (expectedInterval.inMilliseconds * thresholdMultiplier).round();
    return next.difference(previous).inMilliseconds > thresholdMs;
  }

  int _binarySearchIndex(DateTime targetTime) {
    int low = 0;
    int high = _items.length - 1;

    while (low <= high) {
      int mid = (low + high) ~/ 2;
      final midTime = _items[mid].time;
      if (midTime.isBefore(targetTime)) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }
}

/// Canlı grafik için Firestore 'dakikalik' koleksiyonunu hafif (limit: 1)
/// snapshot ile dinleyen, pencere geçmişini yöneten reaktif servis.
class LiveSeriesService extends ChangeNotifier {
  final FirebaseFirestore? _customFirestore;
  final SolarRepository? _customRepository;
  final PanelPaths? _customPaths;
  final SolarSeriesBuffer _buffer;
  final DateTime Function() _now;

  late final FirebaseFirestore _firestore = _customFirestore ?? FirebaseFirestore.instance;
  late final SolarRepository _repository = _customRepository ?? SolarRepository(paths: _customPaths);
  late final PanelPaths paths = _customPaths ?? _customRepository?.paths ?? const PanelPaths(SolarRepository.defaultLegacyPanel);

  SolarRepository get repository => _repository;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _liveSubscription;
  bool _disposed = false;

  /// Çıkışta dinleme durdurulduktan sonra süren yükleme yeniden abone olmasın.
  bool _stopped = false;
  Timer? _retryTimer;
  int _retryCount = 0;

  /// Firestore hata veren dinleyiciyi kapatır; bu aralıklarla yeniden kurulur
  /// (30 sn, 1, 2, 4, 8 ve sonrasında 10 dk).
  static Duration retryDelay(int attempt) {
    final seconds = 30 * (1 << attempt.clamp(0, 5));
    return Duration(seconds: seconds > 600 ? 600 : seconds);
  }

  /// Servisin dispose edilip edilmediği.
  bool get isDisposed => _disposed;

  Duration _window = const Duration(hours: 24);
  Duration _bufferRetention = const Duration(hours: 24);
  DateTime? _oldestLoadedTime;
  bool _isConnected = true;
  bool _isLoading = false;
  String? _errorMessage;
  DateTime? _lastDataTime;

  LiveSeriesService({
    FirebaseFirestore? firestore,
    SolarRepository? repository,
    PanelPaths? paths,
    Panel? panel,
    SolarSeriesBuffer? buffer,
    DateTime Function()? now,
  })  : _customFirestore = firestore,
        _customRepository = repository,
        _customPaths = paths ?? (panel != null ? PanelPaths(panel) : null),
        _buffer = buffer ?? SolarSeriesBuffer(),
        _now = now ?? DateTime.now;

  List<SolarData> get series => _buffer.items;
  /// En son ölçüm (ham, ortalamasız); tampon boşsa null.
  SolarData? get latest => _buffer.isEmpty ? null : _buffer.last;
  Duration get window => _window;
  bool get isConnected => _isConnected;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  DateTime? get lastDataTime => _lastDataTime;
  SolarSeriesBuffer get buffer => _buffer;

  /// Son alınan veri noktası
  SolarData? get latestData => _buffer.isNotEmpty ? _buffer.last : null;

  /// Son verinin üzerinden geçen gecikme süresi
  Duration? get delayFromNow =>
      _lastDataTime != null ? _now().difference(_lastDataTime!) : null;

  /// Servisi başlatır:
  /// 1. Seçilen [initialWindow] kadar geçmiş veriyi çeker (varsayılan: son 24 saat).
  /// 2. Ardından limit(1) canlı dinleyicisini kurar (Firestore okuma maliyetini minimumda tutar).
  Future<void> initialize({Duration initialWindow = const Duration(hours: 24)}) async {
    _window = initialWindow;
    if (_window > _bufferRetention) {
      _bufferRetention = _window;
    }
    _isLoading = true;
    _stopped = false;
    _errorMessage = null;
    notifyListeners();

    try {
      if (_repository.dbUsesIntTimestamp == null) {
        await _repository.detectTimestampType();
      }

      final DateTime now = _now();
      final DateTime cutoff = now.subtract(_bufferRetention);
      _oldestLoadedTime = cutoff;

      // Maliyet Kontrolü: Yalnızca seçili pencere kadar tek seferlik geçmiş çekilir
      final snapshot = await paths
          .dakikalikRef(_firestore)
          .where('zaman_damgasi', isGreaterThanOrEqualTo: _repository.getZdQueryValue(cutoff))
          .orderBy('zaman_damgasi', descending: false)
          .get();

      int skippedCount = 0;
      final items = <SolarData>[];
      final maxFutureTime = now.add(kFutureSkewTolerance);

      for (final doc in snapshot.docs) {
        final solarData = SolarData.fromJsonOrNull(doc.data());
        if (solarData == null) {
          skippedCount++;
        } else if (solarData.time.isAfter(maxFutureTime)) {
          skippedCount++;
          debugPrint('LiveSeriesService._loadInitialData: Gelecek tarihli kayıt (skew > ${kFutureSkewTolerance.inHours}sa) atlandı: ${solarData.time}');
        } else {
          items.add(solarData);
        }
      }

      if (skippedCount > 0) {
        debugPrint('LiveSeriesService._loadInitialData: $skippedCount geçersiz/gelecek tarihli kayıt atlandı.');
      }

      _buffer.addAll(items);
      _buffer.pruneOlderThan(cutoff);

      if (_buffer.isNotEmpty) {
        _lastDataTime = _buffer.last.time;
      }
      _isConnected = !snapshot.metadata.isFromCache;
    } catch (e) {
      _errorMessage = 'Canlı veri geçmişi yüklenemedi: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    _startLiveSubscription();
  }

  /// Canlı dinleyicinin sonucu bu kadar belgeyi aşınca son veriden yeniden başlatılır.
  static const int kLiveReanchorThreshold = 500;

  /// Son bilinen ölçümden sonraki TÜM belgeleri dinler. (Eskiden yalnızca en son
  /// belge dinleniyordu; cihaz tek seferde birden fazla ölçüm yüklediğinde
  /// sonuncusu dışındakiler grafiğe gelmiyordu.)
  void _startLiveSubscription() {
    _retryTimer?.cancel();
    _liveSubscription?.cancel();
    _liveSubscription = null;
    if (_disposed || _stopped) return;
    // Hiç veri yoksa tampon süresinin başından dinle: cihazın geç yüklediği eski ölçümler de gelsin.
    final anchor = _lastDataTime ?? _now().subtract(_bufferRetention);
    try {
      _liveSubscription = paths
          .dakikalikRef(_firestore)
          .where('zaman_damgasi', isGreaterThan: _repository.getZdQueryValue(anchor))
          .orderBy('zaman_damgasi')
          .snapshots()
          .listen(
        (snapshot) {
          _isConnected = !snapshot.metadata.isFromCache;
          if (_isConnected) _retryCount = 0;
          bool hasNew = false;
          final maxFutureTime = _now().add(kFutureSkewTolerance);

          for (final change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added ||
                change.type == DocumentChangeType.modified) {
              final docData = change.doc.data();
              if (docData != null) {
                final solarData = SolarData.fromJsonOrNull(docData);
                if (solarData == null) {
                  debugPrint('LiveSeriesService: Geçersiz/çözülemeyen zaman damgalı canlı kayıt atlandı.');
                } else if (solarData.time.isAfter(maxFutureTime)) {
                  debugPrint('LiveSeriesService: Gelecek tarihli canlı kayıt (skew > ${kFutureSkewTolerance.inHours}sa) atlandı: ${solarData.time}');
                } else {
                  _buffer.add(solarData);
                  if (_lastDataTime == null || solarData.time.isAfter(_lastDataTime!)) {
                    _lastDataTime = solarData.time;
                  }
                  hasNew = true;
                }
              }
            }
          }

          if (hasNew) {
            _buffer.pruneOlderThan(_now().subtract(_bufferRetention));
            _errorMessage = null;
            notifyListeners();
          }

          // Sorgu sonucu sınırsız büyümesin: belirli bir boyuttan sonra son veriden yeniden dinle.
          if (snapshot.size > kLiveReanchorThreshold && _lastDataTime != null) {
            scheduleMicrotask(_startLiveSubscription);
          }
        },
        onError: (err) {
          // Kota veya yetki hatası internet kesintisi değildir
          if (err is FirebaseException && err.code == 'unavailable') _isConnected = false;
          _errorMessage = 'Canlı bağlantı hatası: $err';
          debugPrint('LiveSeriesService: dinleyici kapandı, yeniden kurulacak: $err');
          _liveSubscription = null;
          _retryTimer?.cancel();
          _retryTimer = Timer(retryDelay(_retryCount++), _startLiveSubscription);
          notifyListeners();
        },
      );
    } catch (e) {
      _errorMessage = 'Canlı dinleyici başlatılamadı: $e';
      notifyListeners();
    }
  }

  /// Zaman penceresini günceller (örn. 15 dk, 1 sa, 6 sa, 24 sa).
  /// Pencere daraltılıyorsa Firestore sorgusu yapılmaz; tampon 24 saatlik veriyi
  /// (dashboard geçmişi için) korumaya devam eder.
  /// Pencere genişletiliyorsa yalnızca aradaki eksik geçmiş aralığı sorgulanır.
  Future<void> setWindow(Duration newWindow) async {
    if (newWindow == _window) return;

    final DateTime now = _now();
    final DateTime newCutoff = now.subtract(newWindow);

    if (newWindow <= _window) {
      // Daralma: Firestore sorgusu gerekmez; tampon 24h retention'ı korur
      _window = newWindow;
      _buffer.pruneOlderThan(now.subtract(_bufferRetention));
      notifyListeners();
      return;
    }

    // Genişleme: Eksik olan aralığı Firestore'dan tamamla
    final DateTime? currentOldest = _oldestLoadedTime ?? (_buffer.isNotEmpty ? _buffer.first.time : null);

    if (currentOldest != null && currentOldest.isAfter(newCutoff)) {
      _isLoading = true;
      notifyListeners();

      try {
        // [newCutoff, currentOldest) aralığındaki ek geçmiş çekilir
        final snapshot = await paths
            .dakikalikRef(_firestore)
            .where('zaman_damgasi', isGreaterThanOrEqualTo: _repository.getZdQueryValue(newCutoff))
            .where('zaman_damgasi', isLessThan: _repository.getZdQueryValue(currentOldest))
            .orderBy('zaman_damgasi', descending: false)
            .get();

        int skippedCount = 0;
        final additionalDocs = <SolarData>[];
        final maxFutureTime = now.add(kFutureSkewTolerance);

        for (final doc in snapshot.docs) {
          final data = SolarData.fromJsonOrNull(doc.data());
          if (data == null) {
            skippedCount++;
          } else if (data.time.isAfter(maxFutureTime)) {
            skippedCount++;
            debugPrint('LiveSeriesService.setWindow: Gelecek tarihli kayıt (skew > ${kFutureSkewTolerance.inHours}sa) atlandı: ${data.time}');
          } else {
            additionalDocs.add(data);
          }
        }

        if (skippedCount > 0) {
          debugPrint('LiveSeriesService.setWindow: $skippedCount geçersiz/gelecek tarihli kayıt atlandı.');
        }

        _buffer.addAll(additionalDocs);
        _oldestLoadedTime = newCutoff;
      } catch (e) {
        debugPrint('Ek geçmiş çekilirken hata: $e');
      } finally {
        _isLoading = false;
      }
    }

    _window = newWindow;
    if (_window > _bufferRetention) {
      _bufferRetention = _window;
    }
    _buffer.pruneOlderThan(now.subtract(_bufferRetention));
    notifyListeners();
  }

  /// Dışarıda saptanan bağlantı durumunu işler. Firestore, internet kopunca
  /// dinleyiciye yeni olay göndermediğinden durum buradan bildirilir.
  void setConnected(bool connected) {
    if (_disposed || _isConnected == connected) return;
    _isConnected = connected;
    notifyListeners();
  }

  /// Yalnızca canlı dinleyici aboneliğini iptal eder. Tampona ve listener'lara dokunmaz.
  void stopListening() {
    _stopped = true;
    _retryTimer?.cancel();
    _liveSubscription?.cancel();
    _liveSubscription = null;
  }

  /// Dispose sonrasında biten yüklemeler hata vermeden yok sayılır.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Belleği ve kaynakları serbest bırakır. İdempotenttir (ikinci çağrıda hata vermez).
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _retryTimer?.cancel();
    _liveSubscription?.cancel();
    _liveSubscription = null;
    _buffer.clear();
    super.dispose();
  }
}
