import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' show Excel;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controllers/dashboard_settings.dart';
import '../controllers/history_controller.dart';
import '../controllers/report_controller.dart';
import '../main.dart' show themeNotifier;
import '../models/panel.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';
import '../services/auth_service.dart';
import '../services/live_series_service.dart';
import '../services/panel_paths.dart';
import '../services/solar_repository.dart';
import '../services/report_service.dart';
import '../services/export_service.dart';
import '../services/fcm_service.dart';
import '../services/session_service.dart';
import 'dashboard/settings_tab.dart';
import 'dashboard/history_tab.dart';
import 'dashboard/reports_tab.dart';
import 'dashboard/charts_tab.dart';
import 'dashboard/live_tab.dart';
import '../utils/cache_parser.dart';
import '../utils/chart_utils.dart';
import '../utils/energy_resolver.dart';
import '../widgets/fade_slide.dart';
import '../widgets/pulsing_ring_icon.dart';
import '../services/performance_service.dart';
import '../widgets/performance_section.dart';
import '../widgets/scale_button.dart';
import '../utils/live_stats.dart';
import '../services/member_service.dart';
import 'members_page.dart';
import '../utils/unit_format.dart';
import '../widgets/birim_fiyat_dialog.dart';


class SolarDashboardPage extends StatefulWidget {
  final SolarRepository? repository;
  final Panel? panel;
  final List<Panel>? userPanels;
  final void Function(Panel panel)? onPanelChanged;
  final FcmService? fcmService;
  final Future<bool> Function()? internetChecker;

  /// Birim fiyatı kaydeder ve [panel]'i günceller (bkz. [PanelRepository.saveBirimFiyat]).
  final Future<bool> Function(double value)? onSaveBirimFiyat;

  /// Oturumdaki kullanıcının bu paneldeki yetkisi.
  final PanelRole role;

  /// Ayarlar sekmesindeki "Cihaz Ekle" için; verilmezse seçenek gizlenir.
  final Future<void> Function()? onAddDevice;

  const SolarDashboardPage({
    super.key,
    this.repository,
    this.panel,
    this.userPanels,
    this.onPanelChanged,
    this.fcmService,
    this.internetChecker,
    this.onSaveBirimFiyat,
    this.role = PanelRole.sahip,
    this.onAddDevice,
  });

  @override
  State<SolarDashboardPage> createState() => _SolarDashboardPageState();
}

class _SolarDashboardPageState extends State<SolarDashboardPage> {
  int selectedPage = 0;

  // Cihazda saklanan uyarı tercihleri ve grafik ayarları
  final DashboardSettings _settings = DashboardSettings();
  String cacheSizeStr = '0 KB';

  // Çevrimdışı Mod Durumu
  bool isOffline = false;
  Timer? _connectivityTimer;

  /// Anlık kesintide ekran titremesin: art arda bu kadar başarısız kontrolde çevrimdışı sayılır.
  static const int _offlineAfterFailures = 2;
  int _failedChecks = 0;
  StreamSubscription<QuerySnapshot>? _saatlikSubscription;
  StreamSubscription<QuerySnapshot>? _bildirimlerSubscription;


  // Veritabanı bildirimleri
  List<Map<String, dynamic>> _dbNotifications = [];
  final Set<String> _dismissedNotificationIds = {};

  // Dakikalık veri durumu (Anlık & Ana Grafik)
  List<SolarData?> history = [];
  bool isLoading = true;
  String? errorMessage;

  // Enerji verisi (saatlik)
  // Firebase'de 'sensorVerisi/olcumler/saatlik' koleksiyonunda
  // 'enerji_kwh' alanı varsa ve geçerli saatle eşleşiyorsa oradan okunur;
  // yoksa veya saat uyuşmuyorsa anlık verilerden tahmini hesaplanır.
  double? latestEnerjiKwh;
  DateTime? latestEnerjiBucket;
  double? _lastDocEnerji;
  DateTime? _lastDocBucket;

  late final FcmService _fcmService;
  void Function(int page)? _navigationCallback;

  late final Panel _panel;
  late final PanelPaths _panelPaths;
  late final SolarRepository _repository;
  late final LiveSeriesService _liveSeriesService;
  late final HistoryController _history;
  late final ReportController _reports;
  String _appVersion = 'v1.0.0';

  @override
  void initState() {
    super.initState();
    _panel = widget.panel ?? SolarRepository.defaultLegacyPanel;
    _panelPaths = PanelPaths(_panel);
    _repository = widget.repository ?? SolarRepository(paths: _panelPaths);
    _liveSeriesService = LiveSeriesService(repository: _repository, paths: _panelPaths);
    _liveSeriesService.addListener(_onLiveSeriesUpdated);
    _liveSeriesService.initialize(initialWindow: const Duration(hours: 24));
    _history = HistoryController(
      panelId: _panel.id,
      loadDay: (start, end) async {
        final r = await _rawLoader(maxRecords: kHistoryMaxRecords)(start, end);
        return DayLoad(r.docs, truncated: r.limitReached);
      },
    )..addListener(_onControllerChanged);
    _reports = ReportController(
      loadSummaries: (startKey, endKey) => ReportService.loadDailySummaries(
        paths: _panelPaths,
        startKey: startKey,
        endKey: endKey,
      ),
      rawLoaderFactory: ({required int maxRecords}) => _rawLoader(maxRecords: maxRecords, serverOnly: true),
      saveSummary: _panel.eskiYol || !widget.role.canEdit
          ? null
          : (dayKey, totals) => ReportService.saveDailySummary(paths: _panelPaths, dayKey: dayKey, totals: totals),
      birimFiyat: _panel.gecerliBirimFiyat,
    )..addListener(_onControllerChanged);
    _settings.addListener(_onControllerChanged);
    _watchMembers();
    _loadAppVersion();
    _loadSettings();
    _initialLoad();
    if (widget.fcmService != null) {
      _fcmService = widget.fcmService!;
      _navigationCallback = (page) {
        if (!mounted) return;
        setState(() {
          selectedPage = page;
        });
      };
      _fcmService.attachNavigation(_navigationCallback!);
    } else {
      _navigationCallback = (page) {
        if (!mounted) return;
        setState(() {
          selectedPage = page;
        });
      };
      _fcmService = FcmService(
        repository: _repository,
        onNavigate: _navigationCallback,
      );
      _fcmService.setupFCM();
    }
    _connectivityTimer = Timer.periodic(const Duration(seconds: 10), (_) => _checkInternetConnection());
  }

  StreamSubscription<MembersView>? _membersSubscription;
  int _pendingMemberCount = 0;

  /// Sahip, onay bekleyen istekleri uygulamadayken görür.
  void _watchMembers() {
    if (widget.role != PanelRole.sahip || _panel.eskiYol || !_isFirebaseEnabled) return;
    _membersSubscription = MemberService(panelId: _panel.id).watch().listen(
      (view) {
        if (mounted) setState(() => _pendingMemberCount = view.pending.length);
      },
      onError: (Object e) => debugPrint('Üyelik istekleri dinlenemedi: $e'),
    );
  }

  void _openMembers() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MembersPage(
        service: MemberService(panelId: _panel.id),
        panelName: _panel.ad,
        currentUid: FirebaseAuth.instance.currentUser?.uid ?? '',
        currentName: AuthService.displayName(FirebaseAuth.instance.currentUser?.email),
      ),
    ));
  }

  double get _birimFiyat => (widget.panel ?? _panel).gecerliBirimFiyat;

  @override
  void didUpdateWidget(covariant SolarDashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reports.birimFiyat = _birimFiyat;
  }

  Future<void> _editBirimFiyat() async {
    final saved = await showBirimFiyatDialog(context, current: _birimFiyat, onSave: widget.onSaveBirimFiyat!);
    if (saved == null) return;
    _showSnack(saved
        ? 'Birim fiyat kaydedildi.'
        : 'Sunucuya ulaşılamadı. Birim fiyat, bağlantı gelince kaydedilecek.');
  }

  /// Ham ölçümleri sayfalı ve en fazla [maxRecords] kayıtla okuyan yükleyici.
  RawRangeLoader _rawLoader({required int maxRecords, bool serverOnly = false}) => (start, end) => ReportService.fetchReportData(
        repository: _repository,
        start: start,
        end: end,
        maxRecords: maxRecords,
        serverOnly: serverOnly,
      );

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = info.buildNumber.isNotEmpty
            ? 'v${info.version}+${info.buildNumber}'
            : 'v${info.version}';
      });
    } catch (e) {
      debugPrint("Sürüm bilgisi alınamadı: $e");
    }
  }

  void _onLiveSeriesUpdated() {
    if (!mounted) return;
    final bufferItems = _liveSeriesService.series;
    if (bufferItems.isNotEmpty) {
      final loadedData = ChartUtils.groupAndAverageBlocks(bufferItems, maxBlocks: kDailyBlocksCount);
      final now = DateTime.now();
      final energy = resolveHourlyEnergy(
        docValue: _lastDocEnerji,
        docBucket: _lastDocBucket,
        history: loadedData,
        now: now,
      );
      setState(() {
        history = loadedData;
        latestEnerjiKwh = energy;
        latestEnerjiBucket = energy != null ? hourBucketOf(now) : null;
        isLoading = false;
        isOffline = !_liveSeriesService.isConnected;
        errorMessage = null;
      });
      _saveDataToCache();
    } else {
      setState(() {
        isLoading = _liveSeriesService.isLoading && history.isEmpty;
        isOffline = !_liveSeriesService.isConnected;
        if (_liveSeriesService.errorMessage != null && history.isEmpty) {
          errorMessage = _liveSeriesService.errorMessage;
        }
      });
      if (history.isEmpty && !_liveSeriesService.isLoading) {
        _loadDataFromCache();
      }
    }
  }

  Future<void> _logout() async {
    _showSnack('Çıkış yapılıyor...');
    try {
      // Bu sayfanın Firestore dinleyicilerini durdur
      _saatlikSubscription?.cancel();
      _saatlikSubscription = null;
      _bildirimlerSubscription?.cancel();
      _bildirimlerSubscription = null;
      _membersSubscription?.cancel();
      _liveSeriesService.stopListening();
      _connectivityTimer?.cancel();
      _connectivityTimer = null;

      // Token temizliği, panel önbelleği ve oturum kapatma.
      // Yönlendirmeyi main.dart'taki authStateChanges StreamBuilder'ı yapar.
      await SessionService().logout(_fcmService);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Çıkış yapılırken bir hata oluştu: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: Theme.of(dialogContext).cardColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Çıkış Yap'),
          content: const Text('Oturumunuz kapatılacaktır. Devam etmek istiyor musunuz?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('İptal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(dialogContext);
                _logout();
              },
              child: const Text('Çıkış Yap'),
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _liveSeriesService.removeListener(_onLiveSeriesUpdated);
    _liveSeriesService.dispose();
    _history.dispose();
    _reports.dispose();
    _settings.dispose();
    _connectivityTimer?.cancel();
    _saatlikSubscription?.cancel();
    _bildirimlerSubscription?.cancel();
    _membersSubscription?.cancel();
    if (_navigationCallback != null) {
      _fcmService.detachNavigation(_navigationCallback);
    } else {
      _fcmService.detachNavigation();
    }
    if (widget.fcmService == null) {
      _fcmService.cancelSubscriptions();
    }
    super.dispose();
  }

  bool get _isFirebaseEnabled {
    try {
      Firebase.app();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _checkInternet() async {
    if (widget.internetChecker != null) {
      return widget.internetChecker!();
    }
    if (kIsWeb) return true;
    if (!_isFirebaseEnabled) return false;
    try {
      final result = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _initialLoad() async {
    bool hasInternet = await _checkInternet();
    if (!mounted) return;
    _setOffline(!hasInternet);
    if (hasInternet && _isFirebaseEnabled) {
      await _repository.detectTimestampType();
      if (!mounted) return;
      _setupEnerjiListener();
      _setupBildirimlerListener();
      _loadHistory(_history.selectedDate);
    } else {
      _loadDataFromCache();
    }
  }

  /// Bağlantı durumunu hem sayfaya hem canlı servise (grafik rozeti) işler.
  void _setOffline(bool offline) {
    _failedChecks = 0;
    setState(() => isOffline = offline);
    _liveSeriesService.setConnected(!offline);
  }

  Future<void> _checkInternetConnection() async {
    // Arka planda işletim sistemi ağı kısabilir; yanlış "çevrimdışı" üretmesin
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;

    bool hasInternet = await _checkInternet();
    if (!mounted) return;
    if (!hasInternet) {
      if (!isOffline && ++_failedChecks >= _offlineAfterFailures) _setOffline(true);
      return;
    }
    _failedChecks = 0;
    if (isOffline) {
      _setOffline(false);
      // Bağlantı geri geldiğinde tüm dinleyicileri baştan yıkıp kurmak yerine,
      // Firestore'un kendi otomatik gRPC yeniden bağlantısını koruyoruz.
      // Sadece başlatılmamış olan abonelikleri kuruyoruz:
      if (_liveSeriesService.series.isEmpty) {
        _liveSeriesService.initialize(initialWindow: const Duration(hours: 24));
      }
      if (_saatlikSubscription == null) _setupEnerjiListener();
      if (_bildirimlerSubscription == null) _setupBildirimlerListener();
      _fcmService.setupFCM();
    }
  }

  Future<void> _handleRetry() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });
    bool hasInternet = await _checkInternet();
    if (!mounted) return;
    _setOffline(!hasInternet);
    if (hasInternet) {
      await _repository.detectTimestampType();
      if (!mounted) return;
      await _liveSeriesService.initialize(initialWindow: const Duration(hours: 24));
      if (_saatlikSubscription == null) _setupEnerjiListener();
      if (_bildirimlerSubscription == null) _setupBildirimlerListener();
      _loadHistory(_history.selectedDate);
    } else {
      setState(() => isLoading = false);
    }
  }

  Future<void> _saveDataToCache() async {
    final prefs = await SharedPreferences.getInstance();
    if (history.isNotEmpty) {
      final encoded = encodeCachedHistory(history);
      if (encoded != '[]') {
        await prefs.setString(PanelCacheKeys.history(_panel.id), encoded);
      }
    }
    if (latestEnerjiKwh != null && latestEnerjiBucket != null) {
      await prefs.setDouble(PanelCacheKeys.enerji(_panel.id), latestEnerjiKwh!);
      await prefs.setInt(PanelCacheKeys.enerjiSaat(_panel.id), latestEnerjiBucket!.millisecondsSinceEpoch);
    } else {
      await prefs.remove(PanelCacheKeys.enerji(_panel.id));
      await prefs.remove(PanelCacheKeys.enerjiSaat(_panel.id));
    }
    await _history.saveToCache(prefs);
    if (_dbNotifications.isNotEmpty) {
      await prefs.setString(PanelCacheKeys.notifications(_panel.id), jsonEncode(_dbNotifications));
    }
    _updateCacheSize();
  }

  Future<void> _loadDataFromCache() async {
    final prefs = await SharedPreferences.getInstance();
    await migrateCacheToV2(prefs);

    final cachedHistoryStr = prefs.getString(PanelCacheKeys.history(_panel.id));
    final parsedHistory = parseCachedHistory(cachedHistoryStr);

    if (mounted) {
      setState(() {
        if (parsedHistory.isNotEmpty) {
          history = parsedHistory;
          errorMessage = null;
        }
        isLoading = false;
      });
    }

    final cachedEnerji = prefs.getDouble(PanelCacheKeys.enerji(_panel.id));
    final cachedEnerjiSaat = prefs.getInt(PanelCacheKeys.enerjiSaat(_panel.id));
    if (cachedEnerji != null && cachedEnerjiSaat != null && mounted) {
      final bucket = DateTime.fromMillisecondsSinceEpoch(cachedEnerjiSaat);
      setState(() {
        latestEnerjiKwh = cachedEnerji;
        latestEnerjiBucket = bucket;
      });
    } else if (mounted) {
      setState(() {
        latestEnerjiKwh = null;
        latestEnerjiBucket = null;
      });
    }

    _history.restoreFromCache(prefs);

    final cachedNotifRaw = prefs.getString(PanelCacheKeys.notifications(_panel.id));
    if (cachedNotifRaw != null && mounted) {
      try {
        final List decoded = jsonDecode(cachedNotifRaw);
        setState(() {
          _dbNotifications = decoded
              .map((e) => Map<String, dynamic>.from(e as Map))
              // Çevrimdışı cache'de okundu=true olanları gösterme
              .where((n) => n['okundu'] != true)
              .toList();
        });
      } catch (e) {
        debugPrint("Error parsing cached notifications: $e");
      }
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await _settings.save(prefs);
    _updateCacheSize();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await _settings.load(prefs);
    _liveSeriesService.setWindow(_settings.maxLiveWindow);
    _updateCacheSize();
  }

  Future<void> _updateCacheSize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) setState(() => cacheSizeStr = formatCacheSize(prefs));
    } catch (_) {}
  }

  /// Saatlik enerji verisini Firebase'den dinler.
  /// Firebase'de 'sensorVerisi/olcumler/saatlik' koleksiyonunda
  /// en son belgedeki 'enerji_kwh' alanını okur.
  /// Koleksiyon veya alan yoksa tahminî değer kullanılır.
  void _setupEnerjiListener() {
    _saatlikSubscription?.cancel();
    try {
      _saatlikSubscription = _panelPaths
          .saatlikRef(FirebaseFirestore.instance)
          .orderBy('zaman_damgasi', descending: true)
          .limit(1)
          .snapshots()
          .listen((snapshot) {
        if (!mounted) return;
        final bool fromCache = snapshot.metadata.isFromCache;
        if (!fromCache && isOffline) {
          setState(() => isOffline = false);
        }
        if (snapshot.docs.isEmpty) {
          _lastDocEnerji = null;
          _lastDocBucket = null;
          _hesaplaEnerjidenGuc();
          return;
        }
        final doc = snapshot.docs.first.data();
        final rawEnerji = doc['enerji_kwh'] != null ? (doc['enerji_kwh'] as num).toDouble() : null;
        final docTime = parseZdToDateTime(doc['zaman_damgasi']);
        final docBucket = docTime != null ? hourBucketOf(docTime) : null;

        _lastDocEnerji = rawEnerji;
        _lastDocBucket = docBucket;

        final now = DateTime.now();
        final energy = resolveHourlyEnergy(
          docValue: rawEnerji,
          docBucket: docBucket,
          history: history,
          now: now,
        );

        setState(() {
          latestEnerjiKwh = energy;
          latestEnerjiBucket = energy != null ? hourBucketOf(now) : null;
        });
        _saveDataToCache();
      }, onError: (_) => _hesaplaEnerjidenGuc());
    } catch (_) {
      _hesaplaEnerjidenGuc();
    }
  }

  void _hesaplaEnerjidenGuc() {
    if (!mounted) return;
    final now = DateTime.now();
    final energy = resolveHourlyEnergy(
      docValue: _lastDocEnerji,
      docBucket: _lastDocBucket,
      history: history,
      now: now,
    );
    setState(() {
      latestEnerjiKwh = energy;
      latestEnerjiBucket = energy != null ? hourBucketOf(now) : null;
    });
    _saveDataToCache();
  }

  /// Firestore `bildirimler` koleksiyonunu dinler.
  ///
  /// Doküman şeması:
  ///   - id           : String  (Firestore doküman ID'si)
  ///   - baslik       : String  (bildirim başlığı)
  ///   - mesaj        : String  (bildirim mesajı)
  ///   - tip          : String  (uyari | hata | kritik | bilgi)
  ///   - kategori     : String  (guc_kaybi | firebase_gecikmesi | baglanti)
  ///   - okundu       : bool    (false → aktif, true → okunmuş/gizlenmiş)
  ///   - zaman_damgasi: Timestamp
  void _setupBildirimlerListener() {
    _bildirimlerSubscription?.cancel();
    try {
      _bildirimlerSubscription = _panelPaths
          .bildirimlerRef(FirebaseFirestore.instance)
          .where('okundu', isEqualTo: false)   // Sadece okunmamış bildirimleri al
          .orderBy('zaman_damgasi', descending: true)
          .limit(50)
          .snapshots()
          .listen((snapshot) {
        if (!mounted) return;
        setState(() {
          _dbNotifications = snapshot.docs.map((doc) {
            final data = doc.data();
            data['id'] = doc.id;  // Doküman ID'sini veri içine ekle
            return data;
          }).toList();
        });
        _saveDataToCache();
      }, onError: (e) {
        debugPrint('Bildirim dinleme hatası: $e');
        // Hata durumunda listeyi temizle ve UI'ı güncelle
        if (mounted) {
          setState(() => _dbNotifications = []);
        }
      });
    } catch (e) {
      debugPrint('Bildirim dinleme hatası: $e');
      // Exception durumunda da listeyi temizle ve UI'ı güncelle
      if (mounted) {
        setState(() => _dbNotifications = []);
      }
    }
  }

  Future<void> _loadHistory(DateTime date) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    await _history.load(date, cache: prefs);
    _updateCacheSize();
  }

  Future<void> _selectDate() async {
    final DateTime now = DateTime.now();
    final DateTime firstDate = now.subtract(HistoryController.kMaxLookback);

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _history.selectedDate,
      firstDate: firstDate,
      lastDate: now,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: const Color(0xFF00897B),
            ),
          ),
          child: child!,
        );
      },
    );
    if (!mounted) return;

    if (picked != null && !HistoryController.isSameDay(picked, _history.selectedDate)) {
      await _loadHistory(picked);
    }
  }

  SolarData get latestData => history.last!;

  @override
  Widget build(BuildContext context) {
    return AnimatedTheme(
      duration: const Duration(milliseconds: 300),
      data: Theme.of(context),
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(left: 18, right: 18, top: 18, bottom: 90),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildWarningsList(),
                  _header(),
                  const SizedBox(height: 28),

                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (Widget child, Animation<double> animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0.02, 0),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: KeyedSubtree(
                      key: ValueKey<int>(selectedPage),
                      child: _buildSelectedPage(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildNavBar(),
    ),
  );
}

  Widget _buildSelectedPage() {
    if (selectedPage == 0 || selectedPage == 1) {
      final SolarData? latestData = _latestRaw;
      final DateTime now = DateTime.now();
      final Duration? delay = latestData != null ? now.difference(latestData.time) : null;
      final bool isNight = isNightMode(latestData, now,
          latitude: _panel.konumEnlem, longitude: _panel.konumBoylam);
      final bool isDataDelayed = isDataStale(latestData, now,
          latitude: _panel.konumEnlem, longitude: _panel.konumBoylam);

      // Çevrimdışıyken eldeki son veriler, üstteki uyarıyla birlikte gösterilir
      final bool showWaitingScreen = errorMessage != null || history.isEmpty;

      if (isLoading) {
        return const Padding(
          key: ValueKey('loading'),
          padding: EdgeInsets.all(50.0),
          child: Center(child: CircularProgressIndicator(color: Color(0xFF00897B))),
        );
      } else if (showWaitingScreen) {
        return _buildWaitingForDataScreen(
          isOffline: isOffline,
          errorMessage: errorMessage,
          latestData: latestData,
          delay: delay,
          isDataDelayed: isDataDelayed,
          isNight: isNight,
        );
      } else {
        return Column(
          key: ValueKey('dash_$selectedPage'),
          children: [
            if (selectedPage == 0) _textDashboard(),
            if (selectedPage == 1) _chartDashboard(),
          ],
        );
      }
    } else if (selectedPage == 2) {
      return _historyDashboard();
    } else if (selectedPage == 3) {
      return _reportsPage();
    } else {
      return _settingsPage();
    }
  }

  Widget _buildNavBar() {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B); // Yeni vurgu rengi: Teal
    final Color kLightPrimary = isDark ? const Color(0xFF004D40) : const Color(0xFFE0F2F1); // Açık vurgu
    final Color kInactive = isDark ? Colors.grey[600]! : const Color(0xFF9E9E9E);

    final List<_NavItem> items = [
      _NavItem(icon: Icons.dashboard_rounded, label: 'Anlık'),
      _NavItem(icon: Icons.show_chart_rounded, label: 'Grafik'),
      _NavItem(icon: Icons.history_rounded, label: 'Geçmiş'),
      _NavItem(icon: Icons.assessment_rounded, label: 'Raporlar'),
      _NavItem(icon: Icons.settings_rounded, label: 'Ayarlar'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.08),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 72,
          child: Row(
            children: items.asMap().entries.map((entry) {
              final int i = entry.key;
              final _NavItem item = entry.value;
              final bool selected = selectedPage == i;
              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => selectedPage = i),
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: selected ? kLightPrimary : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          item.icon,
                          color: selected ? kPrimary : kInactive,
                          size: 24,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected ? kPrimary : kInactive,
                          fontSize: 10,
                          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingForDataScreen({
    required bool isOffline,
    required String? errorMessage,
    required SolarData? latestData,
    required Duration? delay,
    required bool isDataDelayed,
    bool isNight = false,
  }) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

    String title = 'Veri Akışı Bekleniyor';
    String description = 'Sistemden canlı veri akışı bekleniyor. Lütfen bekleyin...';
    IconData icon = Icons.cloud_sync_rounded;
    Color statusColor = const Color(0xFF00897B);

    if (isOffline) {
      title = 'Bağlantı Kesildi';
      description = 'İnternet bağlantınız koptu veya veritabanına erişilemiyor. Lütfen ağınızı kontrol edin.';
      icon = Icons.wifi_off_rounded;
      statusColor = Colors.red;
    } else if (errorMessage != null) {
      title = 'Bağlantı Hatası';
      description = 'Veritabanına bağlanırken bir sorun oluştu.\nHata: $errorMessage';
      icon = Icons.error_outline_rounded;
      statusColor = Colors.red;
    } else if (isNight) {
      title = 'Gece Modu / Üretim Yok';
      description = 'Güneş battığı için invertör kapalı ve üretim yapılmıyor. Sabah güneş doğduğunda veri akışı otomatik olarak başlayacaktır.';
      icon = Icons.nightlight_round;
      statusColor = const Color(0xFF5C6BC0);
    } else if (isDataDelayed && latestData != null && delay != null) {
      title = 'Veri Akışı Kesildi';
      String delayText = '';
      if (delay.inSeconds < 60) {
        delayText = '${delay.inSeconds} saniye';
      } else if (delay.inMinutes < 60) {
        delayText = '${delay.inMinutes} dakika';
      } else if (delay.inHours < 24) {
        delayText = '${delay.inHours} saat';
      } else {
        delayText = '${delay.inDays} gün';
      }
      description = 'Cihaz en son $delayText önce veri gönderdi (${_formatDateTime(latestData.time)}). Yeni verilerin gelmesi bekleniyor...';
      icon = Icons.sensors_off_rounded;
      statusColor = Colors.orange;
    }

    return FadeSlide(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PulsingRingIcon(icon: icon, color: statusColor),
              const SizedBox(height: 36),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: kTextDark,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                description,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 40),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 400),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                      blurRadius: 15,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sistem Durumu',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.grey[400] : Colors.grey[700],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildStatusItem(
                      label: 'İnternet Bağlantısı',
                      value: isOffline ? 'Bağlı Değil' : 'Bağlı',
                      isOk: !isOffline,
                      isDark: isDark,
                    ),
                    const Divider(height: 24),
                    _buildStatusItem(
                      label: 'Veritabanı Yayını',
                      value: errorMessage != null ? 'Hata Var' : (isOffline ? 'Kapalı' : 'Aktif'),
                      isOk: errorMessage == null && !isOffline,
                      isDark: isDark,
                    ),
                    const Divider(height: 24),
                    _buildStatusItem(
                      label: isNight ? 'Üretim Durumu' : 'Veri Akışı (Sensör)',
                      value: isNight
                          ? 'Üretim Yok (Gece Modu)'
                          : ((latestData == null) 
                              ? 'Bekleniyor' 
                              : (isDataDelayed ? 'Veri Gelmiyor' : 'Aktif')),
                      isOk: isNight || (latestData != null && !isDataDelayed),
                      isDark: isDark,
                      colorOverride: isNight
                          ? const Color(0xFF5C6BC0)
                          : ((latestData != null && isDataDelayed) ? Colors.orange : null),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 40),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 260),
                child: ScaleButton(
                  onTap: _handleRetry,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: kPrimary,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: kPrimary.withValues(alpha: 0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isLoading) ...[
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ] else ...[
                          const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
                          const SizedBox(width: 8),
                        ],
                        const Flexible(
                          child: Text(
                            'Yeniden Bağlan',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusItem({
    required String label,
    required String value,
    required bool isOk,
    required bool isDark,
    Color? colorOverride,
  }) {
    final Color textColor = colorOverride ?? (isOk ? const Color(0xFF00897B) : Colors.red);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: isDark ? const Color(0xFFB0B0B0) : const Color(0xFF555555),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: textColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    await clearAllCachedData(prefs);
    setState(() {
      history = [];
      latestEnerjiKwh = null;
      latestEnerjiBucket = null;
      _lastDocEnerji = null;
      _lastDocBucket = null;
      _dbNotifications = [];
      _dismissedNotificationIds.clear();
    });
    _history.clear();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cache ve kayıtlı veriler temizlendi.')),
      );
    }
    _updateCacheSize();
  }

  Future<void> _resetCharts() async {
    _settings.resetCharts();
    await _saveSettings();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Grafik ayarları sıfırlandı.')),
      );
    }
  }

  void _onNotificationSettingChanged(String key, bool value) {
    _settings.setNotify(key, value);
    _saveSettings();
  }

  void _onThemeChanged(bool value) async {
    themeNotifier.value = value ? ThemeMode.dark : ThemeMode.light;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDarkMode', value);
  }

  Widget _settingsPage() {
    return SettingsTab(
      isDark: Theme.of(context).brightness == Brightness.dark,
      onThemeChanged: _onThemeChanged,
      notifyPowerDrop: _settings.notify('notifyPowerDrop'),
      notifyConnectivity: _settings.notify('notifyConnectivity'),
      notifyFirebaseDelay: _settings.notify('notifyFirebaseDelay'),
      notifyUretimDurdu: _settings.notify('notifyUretimDurdu'),
      onNotifyChanged: _onNotificationSettingChanged,
      onClearCache: _clearCache,
      cacheSizeStr: cacheSizeStr,
      onResetCharts: _resetCharts,
      appVersion: _appVersion,
      isOffline: isOffline,
      lastDataTimeStr: history.isEmpty ? '-' : _formatDateTime(history.last!.time),
      userEmail: AuthService.displayName(FirebaseAuth.instance.currentUser?.email),
      userUid: FirebaseAuth.instance.currentUser?.uid,
      onLogout: _showLogoutDialog,
      onAddDevice: widget.onAddDevice,
      birimFiyatStr: birimFiyatText(_birimFiyat) +
          ((widget.panel ?? _panel).birimFiyat > 0 ? '' : ' (varsayılan)'),
      onEditBirimFiyat:
          widget.onSaveBirimFiyat == null || _panel.eskiYol || !widget.role.canEdit ? null : _editBirimFiyat,
      role: _panel.eskiYol ? null : widget.role,
      onManageMembers: _panel.eskiYol || widget.role != PanelRole.sahip ? null : _openMembers,
      pendingMemberCount: _pendingMemberCount,
    );
  }

  Widget _buildWarningsList() {
    List<Widget> warningWidgets = [];

    final SolarData? latestData = history.isNotEmpty ? history.last : null;
    final DateTime now = DateTime.now();
    final bool stale = isDataStale(latestData, now,
        latitude: _panel.konumEnlem, longitude: _panel.konumBoylam);

    // 1. Internet Warning (Yerel bağlantı kontrolü)
    if (isOffline && _settings.notify('notifyConnectivity')) {
      warningWidgets.add(_warningBanner(
        icon: Icons.wifi_off_rounded,
        title: 'İnternet bağlantısı kesildi.',
        color: const Color(0xFF00897B),
        onClose: null,
      ));
    }

    if (_pendingMemberCount > 0) {
      warningWidgets.add(_warningBanner(
        icon: Icons.person_add_alt_1_rounded,
        title: '$_pendingMemberCount kullanıcı onayınızı bekliyor.',
        subtitle: 'Ayarlar > Kullanıcılar ve Yetkiler bölümünden onaylayabilir veya reddedebilirsiniz.',
        color: Colors.blue,
        onClose: null,
      ));
    }

    // 2. Veritabanından gelen bildirimler
    for (var notification in _dbNotifications) {
      final String? id = notification['id'];
      final bool okundu = notification['okundu'] ?? false;

      // Okunmuş bildirimleri veya yerel olarak kapatılmış olanları gösterme
      if (okundu || (id != null && _dismissedNotificationIds.contains(id))) {
        continue;
      }

      // 'kategori' (şema standardı) ve geriye uyumluluk için 'kural' alanı birlikte kontrol edilir
      final String kategori = (notification['kategori'] ?? notification['kural'] ?? '').toString().toLowerCase();

      // Gece modundayken veya veri akisi bayat degilken (normal gun batimi kesintisi)
      // firebase gecikmesi / uretim durdu bildirimlerini gosterme
      if ((kategori == 'firebase_gecikmesi' || kategori == 'firebase' || kategori == 'uretim_durdu') && !stale) {
        continue;
      }

      // Bildirim ayarlarına göre filtreleme
      if (!_settings.notify('notifyPowerDrop') && (kategori == 'guc_kaybi' || kategori == 'guc_dususu')) {
        continue;
      }
      if (!_settings.notify('notifyFirebaseDelay') && (kategori == 'firebase_gecikmesi' || kategori == 'firebase')) {
        continue;
      }
      if (!_settings.notify('notifyPanelKritik') && kategori == 'panel_kritik') continue;
      if (!_settings.notify('notifyPanelUyari') && kategori == 'panel_uyari') continue;
      if (!_settings.notify('notifyGerilimDusuk') && kategori == 'gerilim_dusuk') continue;
      if (!_settings.notify('notifyGerilimYuksek') && kategori == 'gerilim_yuksek') continue;
      if (!_settings.notify('notifyUretimDurdu') && kategori == 'uretim_durdu') continue;
      if (!_settings.notify('notifyConnectivity') && (kategori == 'baglanti' || kategori == 'baglanti_kesintisi')) {
        continue;
      }

      final String baslik = notification['baslik'] ?? 'Bildirim';
      final String? mesaj = notification['mesaj'];
      final String tip = (notification['tip'] ?? '').toString().toLowerCase();

      Color color;
      IconData icon;
      switch (tip) {
        case 'kritik':
          color = Colors.red;
          icon = Icons.error_rounded;
          break;
        case 'hata':
          color = Colors.orange;
          icon = Icons.warning_amber_rounded;
          break;
        case 'bilgi':
          color = Colors.blue;
          icon = Icons.info_outline;
          break;
        case 'uyari':
        default:
          color = Colors.amber.shade700;
          icon = Icons.info_rounded;
          break;
      }

      warningWidgets.add(_warningBanner(
        icon: icon,
        title: baslik,
        subtitle: mesaj,
        color: color,
        onClose: id == null
            ? null
            : () {
                setState(() {
                  _dismissedNotificationIds.add(id);
                });
                if (!widget.role.canEdit) return;
                _panelPaths
                    .bildirimlerRef(FirebaseFirestore.instance)
                    .doc(id)
                    .update({'okundu': true})
                    .catchError((e) {
                  debugPrint("Veritabanı bildirim durumu güncellenemedi: $e");
                });
              },
      ));
    }

    // 3. Yerel Firebase gecikme uyarisi: Gunduz saatinde veri akisi gecikmisse ve DB'de henuz aktif bildirim yoksa
    final bool hasDbDelayNotice = _dbNotifications.any((n) {
      final k = (n['kategori'] ?? n['rule'] ?? '').toString().toLowerCase();
      final bool okundu = n['okundu'] ?? false;
      final String? id = n['id'];
      return (k == 'firebase_gecikmesi' || k == 'firebase') && !okundu && !(id != null && _dismissedNotificationIds.contains(id));
    });

    if (stale && _settings.notify('notifyFirebaseDelay') && !isOffline && !hasDbDelayNotice && latestData != null) {
      final delay = now.difference(latestData.time);
      warningWidgets.add(_warningBanner(
        icon: Icons.timer_off_rounded,
        title: 'Veri akışı gecikiyor (son veri: ${delay.inMinutes} dk önce).',
        subtitle: 'Cihazdan veya Firebase üzerinden yeni veri bekleniyor.',
        color: Colors.orange,
        onClose: null,
      ));
    }

    // 4. Güneş varken panel güç üretmiyor
    final double? stoppedIrradiance =
        _settings.notify('notifyUretimDurdu') ? LiveStats.stoppedIrradiance(_liveRawSeries, now) : null;
    if (stoppedIrradiance != null) {
      warningWidgets.add(_warningBanner(
        icon: Icons.power_off_rounded,
        title: 'Panel güç üretmiyor.',
        subtitle: 'Işınım ${stoppedIrradiance.toStringAsFixed(0)} W/m², ama güç 0. '
            'Panel kablosunu, yükü ve akım sensörünü kontrol edin.',
        color: Colors.red,
        onClose: null,
      ));
    }

    if (warningWidgets.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: Column(
            key: ValueKey<int>(warningWidgets.length),
            children: warningWidgets,
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _warningBanner({
    required IconData icon,
    required String title,
    String? subtitle,
    required Color color,
    VoidCallback? onClose,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2.0),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: color.withValues(alpha: 0.85),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onClose != null)
            ScaleButton(
              onTap: onClose,
              child: Padding(
                padding: const EdgeInsets.only(top: 2.0),
                child: Icon(Icons.close, color: color, size: 20),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header() {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);
    final Color kCardBg = Theme.of(context).cardColor;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: kCardBg,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF004D40) : const Color(0xFFE0F2F1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.wb_sunny_rounded, color: kPrimary, size: 22),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Solar Dashboard',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kTextDark,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'Anlık Sistem Takibi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xFF5F6368),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (widget.userPanels != null && widget.userPanels!.length > 1) ...[
                  const SizedBox(height: 6),
                  _buildPanelSelector(kPrimary, isDark),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: _showLogoutDialog,
            icon: const Icon(Icons.logout, color: kPrimary),
            tooltip: 'Çıkış Yap',
          ),
        ],
      ),
    );
  }

  Widget _buildPanelSelector(Color kPrimary, bool isDark) {
    return InkWell(
      key: const ValueKey('panel_selector_button'),
      onTap: _showPanelSelectionModal,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF004D40).withValues(alpha: 0.3) : const Color(0xFFE0F2F1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: kPrimary.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.solar_power_outlined, size: 14, color: kPrimary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                _panel.ad,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: kPrimary),
          ],
        ),
      ),
    );
  }

  void _showPanelSelectionModal() {
    final panels = widget.userPanels ?? [_panel];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Text(
                    'Panel Seçin',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF263238),
                    ),
                  ),
                ),
                const Divider(),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: panels.length,
                    itemBuilder: (context, index) {
                      final item = panels[index];
                      final bool isSelected = item.id == _panel.id;
                      return ListTile(
                        key: ValueKey('panel_item_${item.id}'),
                        leading: Icon(
                          isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: isSelected ? const Color(0xFF00897B) : Colors.grey,
                        ),
                        title: Text(
                          item.ad,
                          style: TextStyle(
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          if (!isSelected) {
                            widget.onPanelChanged?.call(item);
                          }
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }





  /// Anlık sayfa ham ölçümleri kullanır; canlı tampon boşsa (ör. önbellekten
  /// açılış) 10 dakikalık ortalamalara düşülür.
  List<SolarData> get _liveRawSeries {
    final raw = _liveSeriesService.series;
    return raw.isNotEmpty ? raw : history.whereType<SolarData>().toList();
  }

  /// En son ham ölçüm (gecikme ve gece hesabı için).
  SolarData? get _latestRaw =>
      _liveSeriesService.latest ?? (history.isNotEmpty ? history.last : null);

  Widget _textDashboard() {
    return Column(
      children: [
        LiveTab(
          series: _liveRawSeries,
          birimFiyat: _birimFiyat,
          intervalMinutes: _panel.olcumAraligiDk > 0 ? _panel.olcumAraligiDk : kMeasurementIntervalMinutes,
        ),
        const SizedBox(height: 16),
        if (!_panel.eskiYol) _performanceSection(),
      ],
    );
  }

  late final PerformanceService _performanceService = PerformanceService(panel: _panel, canWrite: widget.role.canEdit);

  Widget _performanceSection() {
    return PerformanceSection(
      panelDocStream: _repository.panelDocStream(),
      loadHours: _performanceService.refresh,
      showLowWarning: _settings.notify('notifyPowerDrop'),
      onResetCalibration: widget.role.canEdit ? _performanceService.resetCalibration : null,
    );
  }

  Widget _chartDashboard() {
    return ChartsTab(
      chartConfigs: _settings.chartConfigs,
      liveService: _liveSeriesService,
      isVisible: selectedPage == 1,
      onAddChart: () {
        _settings.addLiveChart();
        _saveSettings();
      },
      onRemoveChart: (index) {
        _settings.removeLiveChart(index);
        _saveSettings();
      },
      onConfigChanged: (index, config) {
        _settings.chartsChanged();
        _saveSettings();
      },
      onWindowChanged: (_) => _saveSettings(),
    );
  }

  Widget _historyDashboard() {
    return HistoryTab(
      selectedDate: _history.selectedDate,
      dayData: _history.dayData,
      previousDayData: _history.previousDayData,
      truncated: _history.truncated,
      fromCache: _history.fromCache,
      isLoading: _history.isLoading,
      errorMessage: _history.errorMessage,
      chartConfigs: _settings.historyChartConfigs,
      onPickDate: _selectDate,
      onAddChart: () {
        _settings.addHistoryChart();
        _saveSettings();
      },
      onRemoveChart: (index) {
        _settings.removeHistoryChart(index);
        _saveSettings();
      },
      onChartConfigChanged: (index, config) {
        _settings.chartsChanged();
        _saveSettings();
      },
      onRetry: () => _loadHistory(_history.selectedDate),
      intervalMinutes: _panel.olcumAraligiDk > 0 ? _panel.olcumAraligiDk : kMeasurementIntervalMinutes,
    );
  }

  String _formatDateTime(DateTime time) {
    final day = time.day.toString().padLeft(2, '0');
    final month = time.month.toString().padLeft(2, '0');
    final year = time.year.toString();
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$day.$month.$year $hour:$minute';
  }

  // ---- RAPORLAR SAYFASI ----

  Widget _reportsPage() {
    final r = _reports;
    return ReportsTab(
      selectedReportType: r.reportType,
      reportYear: r.year,
      reportMonth: r.month,
      selectedSeason: r.season,
      totalPowerReport: r.avgPower,
      totalEnergyReport: r.totalEnergy,
      totalIncomeReport: r.totalIncome,
      isCalculatingReport: r.isCalculating,
      reportErrorMessage: r.errorMessage,
      reportHasData: r.hasData,
      reportLimitReached: r.limitReached,
      excelStartDate: r.excelStart,
      excelEndDate: r.excelEnd,
      isExportingExcel: r.isExportingExcel,
      excelErrorMessage: r.excelErrorMessage,
      onReportTypeChanged: r.setReportType,
      onYearChanged: (val) => r.setYear(int.parse(val)),
      onMonthChanged: (val) => r.setMonth(kMonths.indexOf(val) + 1),
      onSeasonChanged: r.setSeason,
      canCalculate: widget.role.canCalculateReports,
      onCalculate: widget.role.canCalculateReports ? _calculateReport : _calculateAndDownloadPdf,
      onDownloadPdf: _downloadPdfReport,
      onExportExcel: _exportToExcel,
      onPickExcelStartDate: () => _selectExcelDate(true),
      onPickExcelEndDate: () => _selectExcelDate(false),
    );
  }

  void _showSnack(String message, {Color? color, Duration? duration}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: color,
      duration: duration ?? const Duration(seconds: 4),
    ));
  }

  Future<void> _selectExcelDate(bool isStart) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _reports.excelStart : _reports.excelEnd,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: const Color(0xFF00897B),
            ),
          ),
          child: child!,
        );
      },
    );
    if (!mounted || picked == null) return;
    isStart ? _reports.setExcelStart(picked) : _reports.setExcelEnd(picked);
  }

  /// Dosyayı web'de indirir/yazdırır, mobil/masaüstünde belgeler klasörüne kaydedip açar.
  Future<void> _saveAndOpen(List<int> bytes, String fileName, {required bool isPdf}) async {
    if (kIsWeb) {
      if (isPdf) {
        await Printing.layoutPdf(
          onLayout: (PdfPageFormat format) async => Uint8List.fromList(bytes),
          name: fileName,
        );
      } else {
        Excel.decodeBytes(bytes).save(fileName: fileName);
      }
      return;
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes);
    await OpenFilex.open(file.path);
  }

  Future<void> _exportToExcel() async {
    final export = await _reports.buildExcel();
    if (export == null) return;
    try {
      await _saveAndOpen(export.bytes, export.fileName, isPdf: false);
      if (export.limitReached) {
        _showSnack(
          'Kayıt sınırına ulaşıldı; dosya seçilen aralığın yalnızca bir kısmını içeriyor. Daha kısa bir aralık seçin.',
          color: Colors.orange,
        );
      } else if (kIsWeb) {
        _showSnack('Excel dosyası indirildi.');
      }
    } catch (e) {
      _showSnack('Excel kaydedilemedi: $e');
    }
  }

  /// İzleyici raporu ekranda görmez; seçtiği dönemin PDF'ini indirir.
  Future<void> _calculateAndDownloadPdf() async {
    final outcome = await _calculateReport();
    if (outcome == ReportOutcome.ok || outcome == ReportOutcome.limitReached) await _downloadPdfReport();
  }

  Future<ReportOutcome> _calculateReport() async {
    final outcome = await _reports.calculate();
    switch (outcome) {
      case ReportOutcome.futurePeriod:
        _showSnack('Gelecek dönemler için rapor oluşturulamaz.');
      case ReportOutcome.limitReached:
        _showSnack('Veri sınırına ulaşıldı, sonuçlar eksik olabilir.', color: Colors.orange);
      case ReportOutcome.ok:
      case ReportOutcome.noData:
      case ReportOutcome.error:
        break;
    }
    return outcome;
  }

  Future<void> _downloadPdfReport() async {
    try {
      final r = _reports;
      final type = r.resultReportType ?? r.reportType;
      final pdfBytes = await ExportService.generatePdfBytes(
        reportType: type,
        periodRange: r.resultPeriodLabel ?? r.periodLabel,
        avgPower: r.avgPower,
        totalEnergy: r.totalEnergy,
        totalIncome: r.totalIncome,
        reportLimitReached: r.limitReached,
      );
      final String safeType = ExportService.toPdfSafeString(type).toLowerCase();
      final String fileName = 'solar_rapor_${safeType}_${DateTime.now().millisecondsSinceEpoch}.pdf';
      await _saveAndOpen(pdfBytes, fileName, isPdf: true);
      _showSnack(kIsWeb ? 'PDF yazdırma / indirme başlatıldı.' : 'PDF oluşturuldu ve açılıyor.');
    } catch (e) {
      _showSnack('PDF oluşturulamadı: $e');
    }
  }
}

/// Navigation bar öğelerini tutan basit yardımcı veri sınıfı.
class _NavItem {
  final IconData icon;
  final String label;
  const _NavItem({required this.icon, required this.label});
}