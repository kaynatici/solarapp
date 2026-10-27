import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart' show themeNotifier;
import '../models/chart_config.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';
import '../services/live_series_service.dart';
import '../services/notification_service.dart';
import '../services/solar_repository.dart';
import '../utils/chart_utils.dart';
import '../widgets/animated_counter.dart';
import '../widgets/chart_card.dart';
import '../widgets/fade_slide.dart';
import '../widgets/live_chart_card.dart';
import '../widgets/metric_card.dart';
import '../widgets/pulsing_ring_icon.dart';
import '../widgets/scale_button.dart';
import '../widgets/system_status_card.dart';

DateTime _parseZdToDateTime(dynamic raw) => parseZdToDateTime(raw);

class SolarDashboardPage extends StatefulWidget {
  final SolarRepository? repository;
  const SolarDashboardPage({super.key, this.repository});

  @override
  State<SolarDashboardPage> createState() => _SolarDashboardPageState();
}

class _SolarDashboardPageState extends State<SolarDashboardPage> {
  int selectedPage = 0;

  // Bildirim Ayarları
  bool notifyPowerDrop = true;
  bool notifyConnectivity = true;
  bool notifyFirebaseDelay = true;
  bool notifyPanelKritik = true;
  bool notifyPanelUyari = true;
  bool notifyGerilimDusuk = true;
  bool notifyGerilimYuksek = true;
  bool notifyUretimDurdu = true;
  bool notifyKusPisleme = true;
  bool notifyTozPisleme = true;


  // Çevrimdışı Mod Durumu
  bool isOffline = false;
  Timer? _connectivityTimer;
  StreamSubscription<QuerySnapshot>? _saatlikSubscription;
  StreamSubscription<QuerySnapshot>? _bildirimlerSubscription;


  // Veritabanı bildirimleri
  List<Map<String, dynamic>> _dbNotifications = [];
  final Set<String> _dismissedNotificationIds = {};

  // Dakikalık veri durumu (Anlık & Ana Grafik)
  List<SolarData?> history = [];
  bool isLoading = true;
  String? errorMessage;

  // Geçmiş Sayfası Veri Durumu (15 Dakikalık Bloklar)
  DateTime selectedDate = DateTime.now();
  List<SolarData?> historyIntervalData = [];
  bool isLoadingHistory = false;
  String? historyErrorMessage;

  // Enerji verisi (saatlik)
  // Firebase'de 'sensorVerisi/olcumler/saatlik' koleksiyonunda
  // 'enerji_kwh' alanı varsa oradan okunur;
  // yoksa anlık güçten tahmini hesaplanır (kolay değiştirilebilir).
  double? latestEnerjiKwh;

  // Grafik Sayfası Yapılandırması (Anlık veriler)
  List<ChartConfig> chartConfigs = [];
  // Geçmiş Sayfası Yapılandırması (Saatlik veriler)
  List<ChartConfig> historyChartConfigs = [];
  final List<String> xAxisOptions = ['Zaman', 'Gerilim', 'Akım', 'Güç', 'Ortam Sıcaklığı', 'Ortam Nemi', 'Panel Sıcaklığı', 'Işınım'];
  final List<String> yAxisOptions = ['Gerilim', 'Akım', 'Güç', 'Ortam Sıcaklığı', 'Ortam Nemi', 'Panel Sıcaklığı', 'Işınım'];
  final List<String> colorOptions = ['Teal', 'Yeşil', 'Pembe', 'Mavi', 'Kırmızı', 'Sarı', 'Mor', 'Siyah'];

  // Raporlar Sayfası Durumu
  String selectedReportType = ReportType.aylik; 
  int reportYear = DateTime.now().year;
  int reportMonth = DateTime.now().month;
  String selectedSeason = SeasonType.ilkbahar;
  final List<String> seasons = SeasonType.values;
  final List<String> months = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];

  double totalPowerReport = 0;
  double totalEnergyReport = 0;
  double totalIncomeReport = 0;
  bool isCalculatingReport = false;
  String? reportErrorMessage;
  bool reportHasData = true;
  bool reportLimitReached = false;

  // Excel Dışa Aktarma Durumu
  DateTime excelStartDate = DateTime.now();
  DateTime excelEndDate = DateTime.now();
  bool isExportingExcel = false;
  String? excelErrorMessage;
  String cacheSizeStr = '0 KB';

  // FCM Stream Abonelikleri ve Bildirim Tekilleştirme
  StreamSubscription<String?>? _selectNotificationSubscription;
  StreamSubscription<RemoteMessage>? _onMessageSubscription;
  StreamSubscription<RemoteMessage>? _onMessageOpenedAppSubscription;
  StreamSubscription<String>? _onTokenRefreshSubscription;
  final Set<String> _processedMessageIds = <String>{};

  void _cancelFcmSubscriptions() {
    _selectNotificationSubscription?.cancel();
    _selectNotificationSubscription = null;
    _onMessageSubscription?.cancel();
    _onMessageSubscription = null;
    _onMessageOpenedAppSubscription?.cancel();
    _onMessageOpenedAppSubscription = null;
    _onTokenRefreshSubscription?.cancel();
    _onTokenRefreshSubscription = null;
  }

  late final SolarRepository _repository;
  late final LiveSeriesService _liveSeriesService;
  String _appVersion = 'v1.0.0';

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SolarRepository();
    _liveSeriesService = LiveSeriesService(repository: _repository);
    _liveSeriesService.addListener(_onLiveSeriesUpdated);
    _liveSeriesService.initialize(initialWindow: const Duration(hours: 24));
    _loadAppVersion();
    _loadSettings();
    _initialLoad();
    _setupFCM();
    _connectivityTimer = Timer.periodic(const Duration(seconds: 10), (_) => _checkInternetConnection());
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
      setState(() {
        history = loadedData;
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

  Future<void> _setupFCM() async {
    if (kIsWeb) return;
    _cancelFcmSubscriptions();

    try {
      // NotificationService Singleton başlatılması
      await NotificationService().init();

      // Yerel bildirim (Local Notification) tıklama dinleyicisi
      _selectNotificationSubscription = NotificationService.selectNotificationStream.stream.listen((String? payload) {
        if (payload != null && payload.isNotEmpty) {
          try {
            final Map<String, dynamic> data = jsonDecode(payload);
            _handleNotificationTap(data);
          } catch (e) {
            debugPrint("Lokal bildirim payload ayrıştırma hatası: $e");
          }
        }
      });

      // Foreground mesaj dinleyicisi (Uygulama açıkken)
      _onMessageSubscription = FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        // Aynı bildirimin mükerrer gösterilmesini önleme kontrolü
        final String? messageId = message.messageId;
        if (messageId != null && messageId.isNotEmpty) {
          if (_processedMessageIds.contains(messageId)) {
            debugPrint("Mükerrer foreground bildirim engellendi: $messageId");
            return;
          }
          _processedMessageIds.add(messageId);
          if (_processedMessageIds.length > 100) {
            _processedMessageIds.remove(_processedMessageIds.first);
          }
        }

        String title = 'Bildirim';
        String body = '';

        if (message.notification != null) {
          title = message.notification!.title ?? 'Bildirim';
          body = message.notification!.body ?? '';
        } else if (message.data.isNotEmpty) {
          // Data-only mesaj ise
          title = message.data['title'] ?? 'Bildirim';
          body = message.data['body'] ?? '';
        }

        // Yerel bildirimi göster
        NotificationService().showNotification(
          title: title,
          body: body,
          payload: jsonEncode(message.data),
        );
      });

      // Terminated State (Uygulama kapalıyken bildirime tıklanarak açıldığında)
      RemoteMessage? initialMessage = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) {
        debugPrint("Uygulama kapalıyken bildirime tıklanarak açıldı: ${initialMessage.data}");
        _handleNotificationTap(initialMessage.data);
      }

      // Background State (Uygulama arka plandayken bildirime tıklanarak açıldığında)
      _onMessageOpenedAppSubscription = FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        debugPrint("Uygulama arka plandayken bildirime tıklanarak açıldı: ${message.data}");
        _handleNotificationTap(message.data);
      });

      // FCM Token al ve Firestore'a kaydet (giriş yapmış kullanıcı UID'si ile)
      String? token = await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await _saveTokenToFirestore(token);
      }

      // Token yenilendiğinde dinle
      _onTokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        await _saveTokenToFirestore(newToken);
      });

      // Topic aboneliği ("solar_alerts")
      await FirebaseMessaging.instance.subscribeToTopic("solar_alerts");
      debugPrint("Solar alerts topic aboneliği başarıyla tamamlandı.");
    } catch (e) {
      debugPrint("FCM başlatma hatası: $e");
    }
  }

  void _handleNotificationTap(Map<String, dynamic> data) {
    final String kategori = (data['kategori'] ?? data['rule'] ?? '').toString().toLowerCase();
    final String? docId = data['docId'] ?? data['id'];

    int hedefSayfa = 0; // Varsayılan: Anlık (0)
    if (kategori == 'guc_kaybi' || kategori == 'guc_dususu' || kategori == 'firebase_gecikmesi' || kategori == 'firebase' ||
        kategori == 'panel_kritik' || kategori == 'panel_uyari' ||
        kategori == 'gerilim_dusuk' || kategori == 'gerilim_yuksek' ||
        kategori == 'uretim_durdu' || kategori == 'kus_pisleme' || kategori == 'toz_pisleme') {
      hedefSayfa = 0; // Anlık Sayfa
    } else if (kategori == 'baglanti' || kategori == 'baglanti_kesintisi') {
      hedefSayfa = 4; // Ayarlar Sayfası
    }

    setState(() {
      selectedPage = hedefSayfa;
    });

    // Bildirimi Firestore'da okundu: true olarak güncelle
    if (docId != null && docId.isNotEmpty) {
      FirebaseFirestore.instance
          .collection('bildirimler')
          .doc(docId)
          .update({'okundu': true})
          .catchError((e) {
        debugPrint("Veritabanı bildirim durumu güncellenemedi: $e");
      });
    }
  }

  Future<void> _saveTokenToFirestore(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      debugPrint("Kullanıcı oturumu olmadığı için FCM Token kaydedilemedi.");
      return;
    }
    try {
      await _repository.saveFcmToken(
        user.uid,
        user.email ?? '',
        token,
      );
      debugPrint("FCM Token Firestore'a başarıyla kaydedildi (${user.uid}).");
    } catch (e) {
      debugPrint("FCM Token Firestore kaydetme hatası: $e");
    }
  }

  Future<void> _logout() async {
    try {
      // a) Tüm Firestore dinleyicilerini ve FCM aboneliklerini iptal et
      _saatlikSubscription?.cancel();
      _saatlikSubscription = null;
      _bildirimlerSubscription?.cancel();
      _bildirimlerSubscription = null;
      _liveSeriesService.stopListening();
      _connectivityTimer?.cancel();
      _connectivityTimer = null;
      _cancelFcmSubscriptions();

      // b) Hâlâ oturum açıkken kullanicilar/{uid} belgesinden fcmToken alanını sil
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        try {
          await FirebaseFirestore.instance
              .collection('kullanicilar')
              .doc(user.uid)
              .update({'fcmToken': FieldValue.delete()});
        } catch (e) {
          debugPrint("FCM token silme hatası (yutuldu): $e");
        }
      }

      // c) Topic aboneliğinden çık ve token'ı sil (web hariç)
      if (!kIsWeb) {
        try {
          await FirebaseMessaging.instance.unsubscribeFromTopic("solar_alerts");
          await FirebaseMessaging.instance.deleteToken();
        } catch (e) {
          debugPrint("Topic/token çıkış hatası (yutuldu): $e");
        }
      }

      // d) Oturumu kapat
      await FirebaseAuth.instance.signOut();

      // e) Navigator.pushAndRemoveUntil KULLANILMIYOR; yönlendirmeyi main.dart StreamBuilder yapar.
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
    _connectivityTimer?.cancel();
    _saatlikSubscription?.cancel();
    _bildirimlerSubscription?.cancel();
    _cancelFcmSubscriptions();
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
    setState(() => isOffline = !hasInternet);
    if (hasInternet && _isFirebaseEnabled) {
      await _repository.detectTimestampType();
      if (!mounted) return;
      _setupEnerjiListener();
      _setupBildirimlerListener();
      _loadHistoryData(selectedDate);
    } else {
      _loadDataFromCache();
    }
  }

  Future<void> _checkInternetConnection() async {
    // Firestore zaten sunucuya bağlıysa gereksiz DNS sorgusu yapma
    if (!isOffline) return;

    bool hasInternet = await _checkInternet();
    if (!mounted) return;
    if (hasInternet && isOffline) {
      setState(() => isOffline = false);
      // Bağlantı geri geldiğinde tüm dinleyicileri baştan yıkıp kurmak yerine,
      // Firestore'un kendi otomatik gRPC yeniden bağlantısını koruyoruz.
      // Sadece başlatılmamış olan abonelikleri kuruyoruz:
      if (_liveSeriesService.series.isEmpty) {
        _liveSeriesService.initialize(initialWindow: const Duration(hours: 24));
      }
      if (_saatlikSubscription == null) _setupEnerjiListener();
      if (_bildirimlerSubscription == null) _setupBildirimlerListener();
    }
  }

  Future<void> _handleRetry() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });
    bool hasInternet = await _checkInternet();
    if (!mounted) return;
    setState(() => isOffline = !hasInternet);
    if (hasInternet) {
      await _repository.detectTimestampType();
      if (!mounted) return;
      await _liveSeriesService.initialize(initialWindow: const Duration(hours: 24));
      if (_saatlikSubscription == null) _setupEnerjiListener();
      if (_bildirimlerSubscription == null) _setupBildirimlerListener();
      _loadHistoryData(selectedDate);
    } else {
      setState(() => isLoading = false);
    }
  }

  Future<void> _saveDataToCache() async {
    final prefs = await SharedPreferences.getInstance();
    if (history.isNotEmpty) {
      final List<SolarData> validHistoryToCache = history.where((d) => d != null).cast<SolarData>().toList();

      if (validHistoryToCache.isNotEmpty) {
        final jsonList = validHistoryToCache.map((e) => e.toJson()).toList();
        await prefs.setString('cached_history', jsonEncode(jsonList));
      }
    }
    if (latestEnerjiKwh != null) {
      await prefs.setDouble('cached_enerji', latestEnerjiKwh!);
    }
    if (historyIntervalData.isNotEmpty) {
      final jsonList = historyIntervalData.map((e) => e?.toJson()).toList();
      await prefs.setString('cached_history_interval_${_formatDateOnly(selectedDate)}', jsonEncode(jsonList));
    }
    if (_dbNotifications.isNotEmpty) {
      // 'cached_notifications' → güncel anahtar
      await prefs.setString('cached_notifications', jsonEncode(_dbNotifications));
    }
    _updateCacheSize();
  }

  Future<void> _loadDataFromCache() async {
    final prefs = await SharedPreferences.getInstance();
    
    // Load from assets instead of SharedPreferences for extracted data
    try {
      final String jsonString = await rootBundle.loadString('assets/extracted_database.json');
      final Map<String, dynamic> jsonData = jsonDecode(jsonString);
      
      // Extract the history from the JSON structure
      final List cacheEntries = jsonData['data']['flutter.cached_history'] ?? [];
      List rawHistory = [];
      if (cacheEntries.isNotEmpty) {
        rawHistory = cacheEntries.first['value'] ?? [];
      } else {
        // Fallback if structure is different
        final cachedHistoryStr = prefs.getString('cached_history');
        if (cachedHistoryStr != null) {
          rawHistory = jsonDecode(cachedHistoryStr);
        }
      }

      if (rawHistory.isNotEmpty) {
        setState(() {
          history = rawHistory.map((e) => SolarData.fromJson(e)).toList();
          isLoading = false;
          errorMessage = null;
        });
      } else {
        setState(() => isLoading = false);
      }
    } catch (e) {
      debugPrint("Error loading JSON asset: $e");
      final cachedHistory = prefs.getString('cached_history');
      if (cachedHistory != null) {
        final List decoded = jsonDecode(cachedHistory);
        setState(() {
          history = decoded.map((e) => SolarData.fromJson(e)).toList();
          isLoading = false;
          errorMessage = null;
        });
      } else {
        setState(() => isLoading = false);
      }
    }

    final cachedEnerji = prefs.getDouble('cached_enerji');
    if (cachedEnerji != null) {
      setState(() => latestEnerjiKwh = cachedEnerji);
    }

    final cachedInterval = prefs.getString('cached_history_interval_${_formatDateOnly(selectedDate)}');
    if (cachedInterval != null) {
      final List decoded = jsonDecode(cachedInterval);
      setState(() {
        historyIntervalData = decoded.map((e) => e != null ? SolarData.fromJson(e) : null).toList();
        isLoadingHistory = false;
      });
    } else {
      setState(() => isLoadingHistory = false);
    }

    // Yeni anahtar önce denenir; bulunamazsa eski anahtar (geriye uyumluluk) denenir
    final cachedNotifRaw = prefs.getString('cached_notifications')
        ?? prefs.getString('cached_db_notifications');
    if (cachedNotifRaw != null) {
      final List decoded = jsonDecode(cachedNotifRaw);
      setState(() {
        _dbNotifications = decoded
            .map((e) => Map<String, dynamic>.from(e as Map))
            // Çevrimdışı cache'de okundu=true olanları gösterme
            .where((n) => n['okundu'] != true)
            .toList();
      });
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'chartConfigs',
      jsonEncode(chartConfigs.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      'historyChartConfigs',
      jsonEncode(historyChartConfigs.map((e) => e.toJson()).toList()),
    );
    // Bildirim Ayarları
    await prefs.setBool('notifyPowerDrop', notifyPowerDrop);
    await prefs.setBool('notifyConnectivity', notifyConnectivity);
    await prefs.setBool('notifyFirebaseDelay', notifyFirebaseDelay);
    await prefs.setBool('notifyPanelKritik', notifyPanelKritik);
    await prefs.setBool('notifyPanelUyari', notifyPanelUyari);
    await prefs.setBool('notifyGerilimDusuk', notifyGerilimDusuk);
    await prefs.setBool('notifyGerilimYuksek', notifyGerilimYuksek);
    await prefs.setBool('notifyUretimDurdu', notifyUretimDurdu);
    await prefs.setBool('notifyKusPisleme', notifyKusPisleme);
    await prefs.setBool('notifyTozPisleme', notifyTozPisleme);
    _updateCacheSize();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final savedCharts = prefs.getString('chartConfigs');
    final savedHistory = prefs.getString('historyChartConfigs');

    setState(() {
      // Bildirim Ayarları
      notifyPowerDrop = prefs.getBool('notifyPowerDrop') ?? true;
      notifyConnectivity = prefs.getBool('notifyConnectivity') ?? true;
      notifyFirebaseDelay = prefs.getBool('notifyFirebaseDelay') ?? true;
      notifyPanelKritik = prefs.getBool('notifyPanelKritik') ?? true;
      notifyPanelUyari = prefs.getBool('notifyPanelUyari') ?? true;
      notifyGerilimDusuk = prefs.getBool('notifyGerilimDusuk') ?? true;
      notifyGerilimYuksek = prefs.getBool('notifyGerilimYuksek') ?? true;
      notifyUretimDurdu = prefs.getBool('notifyUretimDurdu') ?? true;
      notifyKusPisleme = prefs.getBool('notifyKusPisleme') ?? true;
      notifyTozPisleme = prefs.getBool('notifyTozPisleme') ?? true;

      if (savedCharts != null) {
        try {
          chartConfigs = (jsonDecode(savedCharts) as List)
              .map((e) => ChartConfig.fromJson(e as Map<String, dynamic>))
              .toList();
        } catch (e) {
          // Format uyumsuz ise cache'i temizle ve varsayılan değere dön
          prefs.remove('chartConfigs');
          chartConfigs = [
            ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B))
          ];
        }
      } else {
        chartConfigs = [
          ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B))
        ];
      }

      if (savedHistory != null) {
        try {
          historyChartConfigs = (jsonDecode(savedHistory) as List)
              .map((e) => ChartConfig.fromJson(e as Map<String, dynamic>))
              .toList();
        } catch (e) {
          // Format uyumsuz ise cache'i temizle ve varsayılan değere dön
          prefs.remove('historyChartConfigs');
          historyChartConfigs = [
            ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B))
          ];
        }
      } else {
        historyChartConfigs = [
          ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B))
        ];
      }
    });

    if (chartConfigs.isNotEmpty) {
      Duration maxWin = const Duration(hours: 1);
      for (final c in chartConfigs) {
        if (c.windowDuration > maxWin) maxWin = c.windowDuration;
      }
      _liveSeriesService.setWindow(maxWin);
    }

    _updateCacheSize();
  }

  Future<void> _updateCacheSize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      int totalBytes = 0;
      for (String key in prefs.getKeys()) {
        final value = prefs.get(key);
        if (value is String) {
          totalBytes += value.length; // Karakter sayısı bazlı yaklaşık boyut
        } else if (value is List<String>) {
          for (var s in value) {
            totalBytes += s.length;
          }
        } else {
          totalBytes += 8; // int, double, bool için sabit pay
        }
      }

      if (mounted) {
        setState(() {
          if (totalBytes < 1024) {
            cacheSizeStr = '$totalBytes B';
          } else if (totalBytes < 1024 * 1024) {
            cacheSizeStr = '${(totalBytes / 1024).toStringAsFixed(1)} KB';
          } else {
            cacheSizeStr = '${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
          }
        });
      }
    } catch (_) {}
  }

  /// Saatlik enerji verisini Firebase'den dinler.
  /// Firebase'de 'sensorVerisi/olcumler/saatlik' koleksiyonunda
  /// en son belgedeki 'enerji_kwh' alanını okur.
  /// Koleksiyon veya alan yoksa tahminî değer kullanılır.
  void _setupEnerjiListener() {
    _saatlikSubscription?.cancel();
    try {
      _saatlikSubscription = FirebaseFirestore.instance
          .collection('sensorVerisi')
          .doc('olcumler')
          .collection('saatlik') // <-- Saatlik enerji koleksiyonu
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
          // Firebase'de saatlik kayıt yok → tahmini güçten hesapla
          _hesaplaEnerjidenGuc();
          return;
        }
        final doc = snapshot.docs.first.data();
        final rawEnerji = doc['enerji_kwh'];
        if (rawEnerji != null) {
          setState(() => latestEnerjiKwh = (rawEnerji as num).toDouble());
          _saveDataToCache();
        } else {
          _hesaplaEnerjidenGuc();
        }
      }, onError: (_) => _hesaplaEnerjidenGuc());
    } catch (_) {
      _hesaplaEnerjidenGuc();
    }
  }

  /// Neden Var? (Yedek Enerji Hesaplama Açıklaması):
  /// Canlı sistemde saatlik kümülatif enerji üretimi normal şartlarda Firestore'daki 'saatlik'
  /// koleksiyonunda saklanır. Ancak şu durumlarda bu veriye ulaşılamaz:
  ///   1. Donanım (ESP32 / sensör) yalnızca dakikalık veri gönderip 'saatlik' özet koleksiyonunu henüz doldurmadıysa,
  ///   2. Canlı veritabanındaki saatlik dokümanda 'enerji_kwh' anahtarı null/eksik geliyorsa,
  ///   3. 'saatlik' koleksiyonuna erişimde geçici bir ağ veya yetki hatası oluştuysa.
  ///
  /// Bu fonksiyon, arayüzde enerji metrik kartının boş/0 kalmasını önleyen matematiksel bir yedektir (fallback):
  /// Bellekteki son ölçümlerden (`history`) içinde bulunulan saatin kMeasurementIntervalMinutes (10 dk) kayıtlarını filtreler.
  /// Blok tabanlı SolarRepository.calculateSummaryEnergy kullanarak ölçüm sıklığına göre
  /// formülüyle kümülatif integrali hesaplar ve kWh'a çevirerek ekrana yansıtır.
  void _hesaplaEnerjidenGuc() {
    if (history.isNotEmpty && mounted) {
      final now = DateTime.now();
      // Mevcut saat içindeki verileri bul
      final currentHourData = history.where((d) => 
        d != null && 
        d.time.year == now.year && 
        d.time.month == now.month && 
        d.time.day == now.day && 
        d.time.hour == now.hour
      ).toList();

      if (currentHourData.isNotEmpty) {
        // Blok tabanlı SolarRepository.calculateSummaryEnergy ile frekans-bağımsız hesapla
        final summary = SolarRepository.calculateSummaryEnergy(
          currentHourData.map((d) => d!.toJson()),
        );
        setState(() {
          latestEnerjiKwh = summary['totalEnergy'] ?? 0.0;
        });
      }
    }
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
      _bildirimlerSubscription = FirebaseFirestore.instance
          .collection('bildirimler')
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

  Future<void> _loadHistoryData(DateTime date) async {
    setState(() {
      selectedDate = date;
      isLoadingHistory = true;
      historyErrorMessage = null;
      historyIntervalData = [];
    });

    try {
      final startOfDay = DateTime(date.year, date.month, date.day, 0, 0, 0);
      final endOfDay = DateTime(date.year, date.month, date.day, 23, 59, 59);
      
      // Sorgu değeri veritabanındaki zaman_damgasi tipine göre otomatik seçilir.
      // Tip henüz tespit edilmemişse önce tespit et.
      if (_repository.dbUsesIntTimestamp == null) await _repository.detectTimestampType();
      if (!mounted) return;

      final snapshot = await FirebaseFirestore.instance
          .collection('sensorVerisi')
          .doc('olcumler')
          .collection('dakikalik')
          .where('zaman_damgasi', isGreaterThanOrEqualTo: _repository.getZdQueryValue(startOfDay))
          .where('zaman_damgasi', isLessThanOrEqualTo: _repository.getZdQueryValue(endOfDay))
          .orderBy('zaman_damgasi')
          .get();
      if (!mounted) return;

      List<SolarData> rawData = snapshot.docs.map((doc) {
        return SolarData.fromJson(doc.data());
      }).toList();

      final List<SolarData?> intervalData = ChartUtils.buildDailyIntervals(date, rawData);

      if (mounted) {
        setState(() {
          historyIntervalData = intervalData;
          isLoadingHistory = false;
        });
        _saveDataToCache();
      }
    } catch (e) {
      String msg = e.toString();
      // Firestore index hatası kontrolü
      if (msg.contains('FAILED_PRECONDITION')) {
        msg = 'Firestore index gerekebilir. Firebase Console’daki hata linkinden index oluşturun.';
      }
      if (mounted) {
        setState(() {
          isLoadingHistory = false;
          historyErrorMessage = msg;
        });
      }
    }
  }

  Future<void> _selectDate() async {
    final DateTime now = DateTime.now();
    final DateTime firstDate = now.subtract(const Duration(days: 60));

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: firstDate,
      lastDate: now,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: const Color(0xFF2E7D32),
            ),
          ),
          child: child!,
        );
      },
    );
    if (!mounted) return;

    if (picked != null) {
      if (picked.year != selectedDate.year || 
          picked.month != selectedDate.month || 
          picked.day != selectedDate.day) {
        await _loadHistoryData(picked);
      }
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
      final SolarData? latestData = history.isNotEmpty ? history.last : null;
      final DateTime now = DateTime.now();
      final Duration? delay = latestData != null ? now.difference(latestData.time) : null;
      final bool isNight = isNightMode(latestData?.time, now);
      final bool isDataDelayed = isDataStale(latestData?.time, now);

      final bool showWaitingScreen = isOffline || 
                                    errorMessage != null || 
                                    history.isEmpty;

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
            const SizedBox(height: 28),
            if (selectedPage == 0) _textDashboard(latestData!),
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

  // ignore: unused_element
  Widget _buildEmptyState(String message, String subtitle, IconData icon, {Key? key}) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 80.0, horizontal: 40.0),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF2C2C2E) : Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Icon(icon, size: 64, color: const Color(0xFF00897B)),
            ),
            const SizedBox(height: 32),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF263238),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
            ),
          ],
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
                        const Text(
                          'Yeniden Bağlan',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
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
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: isDark ? const Color(0xFFB0B0B0) : const Color(0xFF555555),
          ),
        ),
        Row(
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
    await prefs.remove('cached_history');
    await prefs.remove('cached_enerji');
    
    // Dinamik tarihli tüm interval cache'lerini bul ve sil
    final allKeys = prefs.getKeys();
    for (String key in allKeys) {
      if (key.startsWith('cached_history_interval_')) {
        await prefs.remove(key);
      }
    }

    // Bildirim cache'ini temizle (güncel ve eski anahtar)
    await prefs.remove('cached_notifications');
    await prefs.remove('cached_db_notifications');

    await prefs.remove('last_sync_time');
    setState(() {
      history = [];
      historyIntervalData = [];
      _dbNotifications = [];
      _dismissedNotificationIds.clear();
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cache ve kayıtlı veriler temizlendi.')),
      );
    }
    _updateCacheSize();
  }

  Future<void> _resetCharts() async {
    setState(() {
      chartConfigs = [
        ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B))
      ];
      historyChartConfigs = [
        ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B))
      ];
    });
    await _saveSettings();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Grafik ayarları sıfırlandı.')),
      );
    }
  }

  String _getCacheSizeInfo() {
    return cacheSizeStr;
  }

  Widget _settingsPage() {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color kPrimary = const Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);
    final Color kSubText = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return Column(
      children: [
        // 1. TEMA AYARLARI
        _buildSettingsSection(
          title: 'Tema Ayarları',
          icon: Icons.palette_outlined,
          isDark: isDark,
          children: [
            _buildSettingRow(
              title: 'Koyu Tema',
              subtitle: isDark ? 'Koyu mod aktif' : 'Açık mod aktif',
              trailing: Switch(
                value: isDark,
                activeThumbColor: kPrimary,
                onChanged: (bool value) async {
                  themeNotifier.value = value ? ThemeMode.dark : ThemeMode.light;
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('isDarkMode', value);
                },
              ),
            ),
          ],
        ),

        // 2. BİLDİRİM AYARLARI
        _buildSettingsSection(
          title: 'Bildirim Ayarları',
          icon: Icons.notifications_none_rounded,
          isDark: isDark,
          children: [
            _buildSettingRow(
              title: 'Güç Düşüşü Uyarısı',
              subtitle: 'Üretim %90 altına düştüğünde uyar',
              trailing: Switch(
                value: notifyPowerDrop,
                activeThumbColor: kPrimary,
                onChanged: (v) => setState(() { notifyPowerDrop = v; _saveSettings(); }),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              title: 'Bağlantı Uyarısı',
              subtitle: 'İnternet kesildiğinde uyar',
              trailing: Switch(
                value: notifyConnectivity,
                activeThumbColor: kPrimary,
                onChanged: (v) => setState(() { notifyConnectivity = v; _saveSettings(); }),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              title: 'Firebase Gecikme Uyarısı',
              subtitle: 'Veri akışı durduğunda uyar',
              trailing: Switch(
                value: notifyFirebaseDelay,
                activeThumbColor: kPrimary,
                onChanged: (v) => setState(() { notifyFirebaseDelay = v; _saveSettings(); }),
              ),
            ),

            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              title: 'Panel Üretim Durdu Uyarısı',
              subtitle: 'Işıma varken güç 0 olduğunda uyar',
              trailing: Switch(
                value: notifyUretimDurdu,
                activeThumbColor: kPrimary,
                onChanged: (v) => setState(() { notifyUretimDurdu = v; _saveSettings(); }),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              title: 'Kuş Pisleme Uyarısı',
              subtitle: 'Kuş pisleme kaynaklı gölgelenmede uyar',
              trailing: Switch(
                value: notifyKusPisleme,
                activeThumbColor: kPrimary,
                onChanged: (v) => setState(() { notifyKusPisleme = v; _saveSettings(); }),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              title: 'Panel Tozlanma Uyarısı',
              subtitle: 'Tozlanma verim kaybı %6 aştığında uyar',
              trailing: Switch(
                value: notifyTozPisleme,
                activeThumbColor: kPrimary,
                onChanged: (v) => setState(() { notifyTozPisleme = v; _saveSettings(); }),
              ),
            ),
          ],
        ),

        // 3. VERİ VE CACHE
        _buildSettingsSection(
          title: 'Veri ve Cache',
          icon: Icons.storage_rounded,
          isDark: isDark,
          children: [
            ListTile(
              title: Text('Cache Temizle', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
              subtitle: Text('Tüm kaydedilmiş verileri siler', style: TextStyle(color: kSubText)),
              trailing: TextButton(
                onPressed: _clearCache,
                child: const Text('TEMİZLE', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Kayıtlı Veri Boyutu:', style: TextStyle(color: kTextDark)),
                  Text(_getCacheSizeInfo(), style: TextStyle(color: kPrimary, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ],
        ),

        // 4. GRAFİK AYARLARI
        _buildSettingsSection(
          title: 'Grafik Ayarları',
          icon: Icons.auto_graph_rounded,
          isDark: isDark,
          children: [
            ListTile(
              title: Text('Yapılandırmaları Sıfırla', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
              subtitle: Text('Grafikleri varsayılan haline döndürür', style: TextStyle(color: kSubText)),
              trailing: TextButton(
                onPressed: _resetCharts,
                child: Text('SIFIRLA', style: TextStyle(color: kPrimary, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),

        // 5. SİSTEM BİLGİLERİ
        _buildSettingsSection(
          title: 'Sistem Bilgileri',
          icon: Icons.info_outline_rounded,
          isDark: isDark,
          children: [
            _buildInfoRow('Uygulama Sürümü', _appVersion, kTextDark, kSubText),
            _buildInfoRow('Firebase Durumu', isOffline ? 'Bağlantı Yok' : 'Aktif', kTextDark, isOffline ? Colors.red : Colors.green),
            _buildInfoRow('İnternet Durumu', isOffline ? 'Bağlı Değil' : 'Bağlı', kTextDark, isOffline ? Colors.red : Colors.green),
            _buildInfoRow('Son Veri Zamanı', history.isEmpty ? '-' : _formatDateTime(history.last!.time), kTextDark, kSubText),
          ],
        ),

        // 6. HAKKINDA
        _buildSettingsSection(
          title: 'Hakkında',
          icon: Icons.help_outline_rounded,
          isDark: isDark,
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Solar Takip Dashboard', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text(
                    'Bu uygulama güneş enerjisi sisteminizin verilerini gerçek zamanlı olarak izlemenizi ve raporlamanızı sağlar.',
                    style: TextStyle(color: kSubText, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  Text('Geliştirici: Ibrahim Kaynatıcı', style: TextStyle(color: kTextDark, fontSize: 13, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Teknolojiler: Flutter, Firebase, Firestore', style: TextStyle(color: kSubText, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),

        // 7. HESAP VE OTURUM
        _buildSettingsSection(
          title: 'Hesap ve Oturum',
          icon: Icons.account_circle_outlined,
          isDark: isDark,
          children: [
            ListTile(
              leading: Icon(Icons.person_outline, color: kPrimary),
              title: Text(
                FirebaseAuth.instance.currentUser?.email ?? 'Oturum Açık',
                style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'UID: ${FirebaseAuth.instance.currentUser?.uid ?? "-"}',
                style: TextStyle(color: kSubText, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Colors.red),
              title: const Text(
                'Çıkış Yap',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'Mevcut cihazdaki kullanıcı oturumunu sonlandırır',
                style: TextStyle(color: kSubText, fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.red),
              onTap: _showLogoutDialog,
            ),
          ],
        ),
        const SizedBox(height: 40),
      ],
    );
  }

  Widget _buildSettingsSection({required String title, required IconData icon, required bool isDark, required List<Widget> children}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Row(
              children: [
                Icon(icon, color: const Color(0xFF00897B), size: 22),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: TextStyle(
                    color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _buildSettingRow({required String title, required String subtitle, required Widget trailing}) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      title: Text(
        title, 
        maxLines: 1, 
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238), fontWeight: FontWeight.w600)
      ),
      subtitle: Text(
        subtitle, 
        maxLines: 2, 
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 12)
      ),
      trailing: trailing,
    );
  }

  Widget _buildInfoRow(String label, String value, Color labelColor, Color valueColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: TextStyle(color: labelColor, fontSize: 14), overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Text(value, style: TextStyle(color: valueColor, fontWeight: FontWeight.bold, fontSize: 14)),
        ],
      ),
    );
  }

  Widget _buildWarningsList() {
    List<Widget> warningWidgets = [];

    final SolarData? latestData = history.isNotEmpty ? history.last : null;
    final DateTime now = DateTime.now();
    final bool stale = isDataStale(latestData?.time, now);

    // 1. Internet Warning (Yerel bağlantı kontrolü)
    if (isOffline && notifyConnectivity) {
      warningWidgets.add(_warningBanner(
        icon: Icons.wifi_off_rounded,
        title: 'İnternet bağlantısı kesildi.',
        color: const Color(0xFF00897B),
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
      if (!notifyPowerDrop && (kategori == 'guc_kaybi' || kategori == 'guc_dususu')) {
        continue;
      }
      if (!notifyFirebaseDelay && (kategori == 'firebase_gecikmesi' || kategori == 'firebase')) {
        continue;
      }
      if (!notifyPanelKritik && kategori == 'panel_kritik') continue;
      if (!notifyPanelUyari && kategori == 'panel_uyari') continue;
      if (!notifyGerilimDusuk && kategori == 'gerilim_dusuk') continue;
      if (!notifyGerilimYuksek && kategori == 'gerilim_yuksek') continue;
      if (!notifyUretimDurdu && kategori == 'uretim_durdu') continue;
      if (!notifyKusPisleme && kategori == 'kus_pisleme') continue;
      if (!notifyTozPisleme && kategori == 'toz_pisleme') continue;
      if (!notifyConnectivity && (kategori == 'baglanti' || kategori == 'baglanti_kesintisi')) {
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
                FirebaseFirestore.instance
                    .collection('bildirimler')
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

    if (stale && notifyFirebaseDelay && !isOffline && !hasDbDelayNotice && latestData != null) {
      final delay = now.difference(latestData.time);
      warningWidgets.add(_warningBanner(
        icon: Icons.timer_off_rounded,
        title: 'Veri akışı gecikiyor (son veri: ${delay.inMinutes} dk önce).',
        subtitle: 'Cihazdan veya Firebase üzerinden yeni veri bekleniyor.',
        color: Colors.orange,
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





  Widget _textDashboard(SolarData data) {
    const Color kPrimary = Color(0xFF00897B);

    final double enerjiKwh = latestEnerjiKwh ?? (data.guc * 1 / 1000);
    final double gucKw = data.guc / 1000;

    final bool isWide = MediaQuery.of(context).size.width > 600;

    return Column(
      children: [
        SystemStatusCard(
          latestData: data,
          isOffline: isOffline,
          errorMessage: errorMessage,
        ),
        const SizedBox(height: 24),
        GridView.count(
          crossAxisCount: _gridCount(context),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          childAspectRatio: _gridAspectRatio(context),
          children: [
            FadeSlide(
              delay: const Duration(milliseconds: 100),
              child: MetricCard(
                title: 'ORTAM SICAKLIĞI',
                numericValue: data.ortamSicaklik,
                unit: ' °C',
                color: kPrimary,
              ),
            ),
            FadeSlide(
              delay: const Duration(milliseconds: 200),
              child: MetricCard(
                title: 'ORTAM NEMİ',
                numericValue: data.ortamNem,
                unit: ' %',
                decimalPlaces: 0,
                color: kPrimary,
              ),
            ),
            FadeSlide(
              delay: const Duration(milliseconds: 300),
              child: MetricCard(
                title: 'PANEL SICAKLIĞI',
                numericValue: data.panelSicaklik,
                unit: ' °C',
                color: kPrimary,
              ),
            ),
            FadeSlide(
              delay: const Duration(milliseconds: 400),
              child: MetricCard(
                title: 'PANEL AKIMI',
                numericValue: data.akim,
                unit: ' A',
                decimalPlaces: 2,
                color: kPrimary,
              ),
            ),
            FadeSlide(
              delay: const Duration(milliseconds: 500),
              child: MetricCard(
                title: 'PANEL GERİLİMİ',
                numericValue: data.gerilim,
                unit: ' V',
                decimalPlaces: 2,
                color: kPrimary,
              ),
            ),
            FadeSlide(
              delay: const Duration(milliseconds: 600),
              child: MetricCard(
                title: 'IŞINIM',
                numericValue: data.isinim,
                unit: ' W/m²',
                decimalPlaces: 0,
                color: kPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: FadeSlide(
                    delay: const Duration(milliseconds: 700),
                    child: _bigStatCard(
                      label: 'ÜRETİLEN GÜÇ',
                      numericValue: gucKw,
                      unit: 'kW',
                      icon: Icons.bolt_rounded,
                      color: kPrimary,
                      decimalPlaces: 3,
                    ),
                  )),
                  const SizedBox(width: 16),
                  Expanded(child: FadeSlide(
                    delay: const Duration(milliseconds: 800),
                    child: _bigStatCard(
                      label: 'ÜRETİLEN ENERJİ',
                      numericValue: enerjiKwh,
                      unit: 'kWh',
                      icon: Icons.energy_savings_leaf_rounded,
                      color: kPrimary,
                      decimalPlaces: 3,
                    ),
                  )),
                ],
              )
            : Column(
                children: [
                  FadeSlide(
                    delay: const Duration(milliseconds: 700),
                    child: _bigStatCard(
                      label: 'ÜRETİLEN GÜÇ',
                      numericValue: gucKw,
                      unit: 'kW',
                      icon: Icons.bolt_rounded,
                      color: kPrimary,
                      decimalPlaces: 3,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FadeSlide(
                    delay: const Duration(milliseconds: 800),
                    child: _bigStatCard(
                      label: 'ÜRETİLEN ENERJİ',
                      numericValue: enerjiKwh,
                      unit: 'kWh',
                      icon: Icons.energy_savings_leaf_rounded,
                      color: kPrimary,
                      decimalPlaces: 3,
                    ),
                  ),
                ],
              ),
      ],
    );
  }

  Widget _bigStatCard({
    required String label,
    required double numericValue,
    required String unit,
    required IconData icon,
    required Color color,
    int decimalPlaces = 1,
  }) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(height: 12),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Flexible(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: AnimatedCounter(
                    value: numericValue,
                    decimalPlaces: decimalPlaces,
                    style: TextStyle(
                      color: color,
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: TextStyle(
                    color: color.withValues(alpha: 0.6),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  double getValue(SolarData? data, String parameter) {
    if (data == null) return 0;
    switch (parameter) {
      case 'Gerilim': return data.gerilim;
      case 'Akım': return data.akim;
      case 'Güç': return data.guc;
      case 'Ortam Sıcaklığı': return data.ortamSicaklik;
      case 'Ortam Nemi': return data.ortamNem;
      case 'Panel Sıcaklığı': return data.panelSicaklik;
      case 'Işınım': return data.isinim;
      default: return 0;
    }
  }

  String getUnit(String parameter) {
    switch (parameter) {
      case 'Gerilim': return 'V';
      case 'Akım': return 'A';
      case 'Güç': return 'W';
      case 'Ortam Sıcaklığı': return '°C';
      case 'Ortam Nemi': return '%';
      case 'Panel Sıcaklığı': return '°C';
      case 'Işınım': return 'W/m²';
      default: return '';
    }
  }

  Color getColorFromName(String colorName) {
    switch (colorName) {
      case 'Turuncu': return Colors.orange;
      case 'Yeşil': return Colors.green;
      case 'Pembe': return Colors.pink;
      case 'Mavi': return Colors.blue;
      case 'Kırmızı': return Colors.red;
      case 'Sarı': return Colors.amber;
      case 'Mor': return Colors.purple;
      case 'Siyah': return Colors.black;
      case 'Teal': return const Color(0xFF00897B);
      default: return const Color(0xFF00897B);
    }
  }

  String getColorName(Color color) {
    if (color == Colors.orange) return 'Turuncu';
    if (color == Colors.green) return 'Yeşil';
    if (color == Colors.pink) return 'Pembe';
    if (color == Colors.blue) return 'Mavi';
    if (color == Colors.red) return 'Kırmızı';
    if (color == Colors.amber) return 'Sarı';
    if (color == Colors.purple) return 'Mor';
    if (color == Colors.black) return 'Siyah';
    if (color == const Color(0xFF00897B)) return 'Teal';
    return 'Teal';
  }

  double normalizeValue(double value, double min, double max) {
    if (max == min) return 0.5;
    double norm = (value - min) / (max - min);
    // 0.1 ile 0.9 arasına sıkıştır (Kenarlara yapışmaması için %10 pay bırakır)
    return 0.1 + (norm * 0.8);
  }

  List<double> getNormalizedValues(List<double> values) {
    if (values.isEmpty) return [];
    double min = values.reduce((a, b) => a < b ? a : b);
    double max = values.reduce((a, b) => a > b ? a : b);
    return values.map((v) => normalizeValue(v, min, max)).toList();
  }

  Widget _chartDashboard() {
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  chartConfigs.add(ChartConfig(
                    xParameter: 'Zaman',
                    y1Parameter: 'Güç',
                    y1Color: const Color(0xFF00897B),
                    timeWindow: '1sa',
                  ));
                });
                _saveSettings();
              },
              icon: const Icon(Icons.add),
              label: const Text('Yeni Grafik Ekle'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00897B),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...chartConfigs.asMap().entries.map((entry) {
          int index = entry.key;
          ChartConfig config = entry.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: _buildDynamicChartCard(config, index),
          );
        }),
      ],
    );
  }

  Widget _buildDynamicChartCard(ChartConfig config, int index) {
    return LiveChartCard(
      config: config,
      liveService: _liveSeriesService,
      isVisible: selectedPage == 1,
      canDelete: chartConfigs.length > 1,
      onDeleteTap: () {
        setState(() {
          chartConfigs.removeAt(index);
        });
        _saveSettings();
      },
      onSettingsTap: () => _showChartSettingsSheet(config),
      onWindowChanged: (_) => _saveSettings(),
    );
  }

  void _showChartSettingsSheet(ChartConfig config) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 28,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
                    blurRadius: 20,
                    offset: const Offset(0, -5),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Grafik Parametreleri',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        _buildDropdown('X Ekseni', config.xParameter, xAxisOptions, (val) {
                          if (val != null) {
                            setSheetState(() => config.xParameter = val);
                            setState(() {});
                            _saveSettings();
                          }
                        }),
                        _buildDropdown('Y1 Ekseni', config.y1Parameter, yAxisOptions, (val) {
                          if (val != null) {
                            setSheetState(() => config.y1Parameter = val);
                            setState(() {});
                            _saveSettings();
                          }
                        }),
                        _buildDropdown('Y2 Ekseni (Opsiyonel)', config.y2Parameter ?? 'Yok', ['Yok', ...yAxisOptions], (val) {
                          setSheetState(() {
                            config.y2Parameter = (val == 'Yok') ? null : val;
                          });
                          setState(() {});
                          _saveSettings();
                        }),
                        _buildDropdown('Y1 Rengi', getColorName(config.y1Color), colorOptions, (val) {
                          if (val != null) {
                            setSheetState(() => config.y1Color = getColorFromName(val));
                            setState(() {});
                            _saveSettings();
                          }
                        }),
                        if (config.y2Parameter != null && config.y2Parameter != 'Yok')
                          _buildDropdown('Y2 Rengi', getColorName(config.y2Color ?? Colors.blue), colorOptions, (val) {
                            if (val != null) {
                              setSheetState(() => config.y2Color = getColorFromName(val));
                              setState(() {});
                              _saveSettings();
                            }
                          }),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Değerleri Normalize Et',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Farklı birimlerdeki eğrileri ortak ölçekte kıyaslar',
                              style: TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                        Switch(
                          value: config.isNormalized,
                          activeThumbColor: kPrimary,
                          onChanged: (val) {
                            setSheetState(() => config.isNormalized = val);
                            setState(() {});
                            _saveSettings();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: const Text('Kaydet ve Kapat', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDropdown(String label, String value, List<String> options, ValueChanged<String?> onChanged) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
            border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade300),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isDense: true,
              dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
              items: options.map((e) => DropdownMenuItem(
                value: e, 
                child: Text(e, style: TextStyle(fontSize: 14, color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238))),
              )).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _historyDashboard() {
    const Color kPrimary = Color(0xFF00897B);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ElevatedButton.icon(
              onPressed: _selectDate,
              icon: const Icon(Icons.calendar_month),
              label: Text('Tarih Seç: ${_formatDateOnly(selectedDate)}'),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
            ),
            ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  historyChartConfigs.add(ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B)));
                });
                _saveSettings();
              },
              icon: const Icon(Icons.add),
              label: const Text('Yeni Grafik Ekle'),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (isLoadingHistory)
          const Padding(
            padding: EdgeInsets.all(50.0),
            child: Center(child: CircularProgressIndicator(color: Color(0xFF00897B))),
          )
        else if (historyErrorMessage != null)
          Padding(
            padding: const EdgeInsets.all(50.0),
            child: Center(
              child: Text(
                historyErrorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red, fontSize: 16),
              ),
            ),
          )
        else if (historyIntervalData.every((d) => d == null))
          const Padding(
            padding: EdgeInsets.all(50.0),
            child: Center(
              child: Text(
                'Seçilen güne ait veri bulunamadı.',
                style: TextStyle(fontSize: 18, color: Colors.grey),
              ),
            ),
          )
        else ...historyChartConfigs.asMap().entries.map((entry) {
          final int index = entry.key;
          final ChartConfig config = entry.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: _buildHistoryChartCard(config, index),
          );
        }),
      ],
    );
  }

  Widget _buildHistoryChartCard(ChartConfig config, int index) {
    String title = config.y1Parameter;
    if (config.y2Parameter != null && config.y2Parameter != 'Yok') {
      title += ' ve ${config.y2Parameter}';
    }
    title += ' / ${config.xParameter} Grafiği';
    if (config.isNormalized) title = '[Normalize] $title';

    return ChartCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 16,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              _buildDropdown('X Ekseni', config.xParameter, xAxisOptions,
                  (val) {
                setState(() => config.xParameter = val!);
                _saveSettings();
              }),
              _buildDropdown('Y1 Ekseni', config.y1Parameter, yAxisOptions,
                  (val) {
                setState(() => config.y1Parameter = val!);
                _saveSettings();
              }),
              _buildDropdown('Y2 Ekseni (Opsiyonel)', config.y2Parameter ?? 'Yok',
                  ['Yok', ...yAxisOptions], (val) {
                setState(() {
                  config.y2Parameter = (val == 'Yok') ? null : val;
                });
                _saveSettings();
              }),
              _buildDropdown('Y1 Rengi', getColorName(config.y1Color), colorOptions,
                  (val) {
                setState(() => config.y1Color = getColorFromName(val!));
                _saveSettings();
              }),
              if (config.y2Parameter != null && config.y2Parameter != 'Yok')
                _buildDropdown('Y2 Rengi', getColorName(config.y2Color ?? Colors.blue),
                    colorOptions, (val) {
                  setState(() => config.y2Color = getColorFromName(val!));
                  _saveSettings();
                }),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Normalize Et',
                      style: TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 32,
                    child: Switch(
                      value: config.isNormalized,
                      activeThumbColor: const Color(0xFF2E7D32),
                      onChanged: (val) {
                        setState(() => config.isNormalized = val);
                        _saveSettings();
                      },
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 4.0),
                child: IconButton(
                  onPressed: historyChartConfigs.length > 1
                      ? () {
                    setState(() => historyChartConfigs.removeAt(index));
                    _saveSettings();
                  }
                      : null,
                  icon: Icon(Icons.delete,
                      color: historyChartConfigs.length > 1 ? Colors.red : Colors.grey),
                  tooltip: 'Grafiği Sil',
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          AspectRatio(
            aspectRatio: 1.2,
            child: historyIntervalData.isEmpty
                ? const Center(child: Text('Veri yok'))
                : LineChart(
                    _dynamicChartData(historyIntervalData, config),
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeInOutCubic,
                  ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            alignment: WrapAlignment.center,
            children: [
              _buildLegendItem(config.y1Parameter, config.y1Color),
              if (config.y2Parameter != null && config.y2Parameter != 'Yok')
                _buildLegendItem(config.y2Parameter!, config.y2Color ?? Colors.blue),
            ],
          ),
        ],
      ),
    );
  }

  // ---- ORTAK GRAFİK FONKSİYONU ----

  /// [dataList]: history (anlık) veya historyIntervalData (geçmiş) listesi.
  LineChartData _dynamicChartData(List<SolarData?> dataList, ChartConfig config) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color gridColor = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.1);
    final Color axisTextColor = isDark ? const Color(0xFFB0B0B0) : const Color(0xFF5F6368);

    double minX = double.infinity;
    double maxX = -double.infinity;

    List<double> y1RawValues = [];
    List<double> y2RawValues = [];
    List<double> xRawValues = [];
    int xIdx = 0;

    for (int i = 0; i < dataList.length; i++) {
      var data = dataList[i];
      if (data == null) continue; // Null verileri grafik hesaplamasında atla
      double xVal = config.xParameter == 'Zaman' ? i.toDouble() : getValue(data, config.xParameter);
      xRawValues.add(xVal);
      if (xVal < minX) minX = xVal;
      if (xVal > maxX) maxX = xVal;
      y1RawValues.add(getValue(data, config.y1Parameter));
      if (config.y2Parameter != null && config.y2Parameter != 'Yok') {
        y2RawValues.add(getValue(data, config.y2Parameter!));
      }
    }

    if (minX == double.infinity) minX = 0;
    if (maxX == -double.infinity) maxX = 1;
    if (minX == maxX) { minX -= 1; maxX += 1; }

    double y1Min = y1RawValues.isNotEmpty ? y1RawValues.reduce((a, b) => a < b ? a : b) : 0;
    double y1Max = y1RawValues.isNotEmpty ? y1RawValues.reduce((a, b) => a > b ? a : b) : 0;
    double y2Min = y2RawValues.isNotEmpty ? y2RawValues.reduce((a, b) => a < b ? a : b) : 0;
    double y2Max = y2RawValues.isNotEmpty ? y2RawValues.reduce((a, b) => a > b ? a : b) : 0;

    List<double> y1DisplayValues = config.isNormalized ? getNormalizedValues(y1RawValues) : y1RawValues;
    List<double> y2DisplayValues = config.isNormalized ? getNormalizedValues(y2RawValues) : y2RawValues;

    List<FlSpot> y1Spots = [];
    List<FlSpot> y2Spots = [];
    double maxY = -double.infinity;

    for (int i = 0; i < dataList.length; i++) {
      var data = dataList[i];
      if (data == null) continue; // Null verileri atla

      double xVal = xRawValues[xIdx];
      double y1Val = y1DisplayValues[xIdx];
      if (!config.isNormalized && y1Val > maxY) maxY = y1Val;
      y1Spots.add(FlSpot(xVal, y1Val));
      if (y2DisplayValues.isNotEmpty) {
        double y2Val = y2DisplayValues[xIdx];
        if (!config.isNormalized && y2Val > maxY) maxY = y2Val;
        y2Spots.add(FlSpot(xVal, y2Val));
      }
      xIdx++;
    }

    if (config.isNormalized) {
      maxY = 1.0;
    } else {
      if (maxY == -double.infinity || maxY <= 0) maxY = 10;
      maxY = (maxY * 1.2).ceilToDouble();
      if (maxY <= 0) maxY = 10;
    }

    if (config.xParameter != 'Zaman') {
      y1Spots.sort((a, b) => a.x.compareTo(b.x));
      if (y2Spots.isNotEmpty) y2Spots.sort((a, b) => a.x.compareTo(b.x));
    }

    double xInterval = config.xParameter == 'Zaman'
        ? (dataList.length > 6 ? (dataList.length / 6).floorToDouble() : 1.0)
        : ((maxX - minX) > 5 ? ((maxX - minX) / 5).floorToDouble() : 1.0);
    if (xInterval <= 0) xInterval = 1.0;

    double yInterval = config.isNormalized ? 0.2
        : (maxY > 100 ? (maxY / 10).ceilToDouble() : (maxY > 10 ? 10 : 1));
    if (yInterval <= 0) yInterval = 1.0;

    return LineChartData(
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (spot) => isDark ? const Color(0xFF2C2C2C) : Colors.white,
          getTooltipItems: (touchedSpots) {
            return touchedSpots.map((spot) {
              bool isY1 = spot.barIndex == 0;
              String param = isY1 ? config.y1Parameter : (config.y2Parameter ?? '');
              String unit = getUnit(param);
              String xStr = '';
              if (config.xParameter == 'Zaman') {
                int idx = spot.x.toInt();
                if (idx >= 0 && idx < dataList.length && dataList[idx] != null) {
                  xStr = _formatTimeOnly(dataList[idx]!.time);
                }
              } else {
                xStr = '${spot.x.toStringAsFixed(1)} ${getUnit(config.xParameter)}';
              }
              double rawVal = spot.y;
              if (config.isNormalized) {
                // Sıkıştırılmış (0.1-0.9) değeri orijinal (0.0-1.0) değerine geri çevir
                double norm = (spot.y - 0.1) / 0.8;
                rawVal = isY1
                    ? norm * (y1Max - y1Min) + y1Min
                    : norm * (y2Max - y2Min) + y2Min;
              }
              String tooltipText = 'X: $xStr\n$param: ${rawVal.toStringAsFixed(2)} $unit';
              if (config.isNormalized) {
                tooltipText += '\nNormalize: ${spot.y.toStringAsFixed(2)}';
              }
              return LineTooltipItem(
                tooltipText,
                TextStyle(
                  color: isY1 ? config.y1Color : (config.y2Color ?? Colors.blue),
                  fontWeight: FontWeight.bold,
                ),
              );
            }).toList();
          },
        ),
      ),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: true,
        horizontalInterval: yInterval,
        verticalInterval: xInterval,
        getDrawingHorizontalLine: (v) => FlLine(color: gridColor, strokeWidth: 1),
        getDrawingVerticalLine: (v) => FlLine(color: gridColor.withValues(alpha: 0.5), strokeWidth: 1),
      ),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 42,
            interval: yInterval,
            getTitlesWidget: (value, meta) => Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: Text(
                config.isNormalized ? value.toStringAsFixed(1) : value.toInt().toString(),
                style: TextStyle(fontSize: 10, color: axisTextColor),
              ),
            ),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 40,
            interval: xInterval,
            getTitlesWidget: (value, meta) {
              if (config.xParameter == 'Zaman') {
                int idx = value.toInt();
                if (idx >= 0 && idx < dataList.length && dataList[idx] != null && value == value.toInt().toDouble()) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Text(_formatTimeOnly(dataList[idx]!.time),
                        style: TextStyle(fontSize: 10, color: axisTextColor)),
                  );
                }
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(value.toStringAsFixed(1), style: TextStyle(fontSize: 10, color: axisTextColor)),
              );
            },
          ),
        ),
      ),
      borderData: FlBorderData(
        show: true,
        border: Border.all(color: gridColor),
      ),
      clipData: const FlClipData.all(),
      minX: config.xParameter != 'Zaman' ? minX - ((maxX - minX) * 0.05) : minX,
      maxX: config.xParameter != 'Zaman' ? maxX + ((maxX - minX) * 0.05) : maxX,
      minY: 0,
      maxY: maxY,
      lineBarsData: [
        LineChartBarData(
          spots: y1Spots,
          isCurved: config.xParameter == 'Zaman',
          preventCurveOverShooting: true,
          color: config.y1Color,
          barWidth: 3,
          dotData: FlDotData(show: y1Spots.length < 50),
          belowBarData: BarAreaData(show: false),
        ),
        if (config.y2Parameter != null && config.y2Parameter != 'Yok')
          LineChartBarData(
            spots: y2Spots,
            isCurved: config.xParameter == 'Zaman',
            preventCurveOverShooting: true,
            color: config.y2Color ?? Colors.blue,
            barWidth: 3,
            dotData: FlDotData(show: y2Spots.length < 50),
            belowBarData: BarAreaData(show: false),
          ),
      ],
    );
  }

  // ---- LEGEND HELPER ----

  Widget _buildLegendItem(String title, Color color) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(title,
            style: TextStyle(
                fontSize: 12, color: isDark ? const Color(0xFFB0B0B0) : const Color(0xFF555555), fontWeight: FontWeight.bold)),
      ],
    );
  }






  int _gridCount(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width > 900) return 3;
    if (width > 600) return 2;
    return 1;
  }

  double _gridAspectRatio(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width > 900) return 2.4;
    if (width > 600) return 2.2;
    if (width < 360) return 3.0; // Çok küçük ekranlarda daha basık kartlar
    return 2.5; 
  }

  String _formatDateOnly(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();
    return '$day.$month.$year';
  }

  String _formatTimeOnly(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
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
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                blurRadius: 15,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rapor Kapsamı Seçin',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kTextDark),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: ReportType.values.map((type) {
                  bool isSelected = selectedReportType == type;
                  return ChoiceChip(
                    label: Text(type),
                    selected: isSelected,
                    onSelected: (val) => setState(() => selectedReportType = type),
                    selectedColor: kPrimary,
                    labelStyle: TextStyle(color: isSelected ? Colors.white : kTextDark),
                    backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                    side: BorderSide(color: isSelected ? kPrimary : (isDark ? Colors.grey.shade800 : Colors.grey.shade300)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (selectedReportType == ReportType.aylik) ...[
                    SizedBox(
                      width: MediaQuery.of(context).size.width > 400 ? 160 : double.infinity,
                      child: _buildReportDropdown(
                        label: 'Ay',
                        value: months[reportMonth - 1],
                        options: reportYear == DateTime.now().year 
                            ? months.sublist(0, DateTime.now().month) 
                            : months,
                        onChanged: (val) => setState(() => reportMonth = months.indexOf(val!) + 1),
                      ),
                    ),
                  ],
                  if (selectedReportType == ReportType.mevsimlik) ...[
                    SizedBox(
                      width: MediaQuery.of(context).size.width > 400 ? 160 : double.infinity,
                      child: _buildReportDropdown(
                        label: 'Mevsim',
                        value: selectedSeason,
                        options: reportYear == DateTime.now().year 
                            ? seasons.sublist(0, seasons.indexOf(_getCurrentSeason()) + 1)
                            : seasons,
                        onChanged: (val) => setState(() => selectedSeason = val!),
                      ),
                    ),
                  ],
                  SizedBox(
                    width: MediaQuery.of(context).size.width > 400 ? 120 : double.infinity,
                    child: _buildReportDropdown(
                      label: 'Yıl',
                      value: reportYear.toString(),
                      options: List.generate(5, (index) => (DateTime.now().year - index).toString()),
                      onChanged: (val) {
                        setState(() {
                          reportYear = int.parse(val!);
                          if (reportYear == DateTime.now().year) {
                            if (reportMonth > DateTime.now().month) reportMonth = DateTime.now().month;
                            int curS = seasons.indexOf(_getCurrentSeason());
                            if (seasons.indexOf(selectedSeason) > curS) selectedSeason = seasons[curS];
                          }
                        });
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ScaleButton(
                onTap: isCalculatingReport ? null : _calculateReport,
                child: SizedBox(
                  width: double.infinity,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: isCalculatingReport ? Colors.grey : kPrimary,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: Alignment.center,
                    child: isCalculatingReport
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Text('Raporu Hesapla', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        if (reportErrorMessage != null)
          Center(child: Text(reportErrorMessage!, style: const TextStyle(color: Colors.red))),
        
        if (!reportHasData)
          Padding(
            padding: const EdgeInsets.only(top: 24, bottom: 8),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? Colors.orange.withValues(alpha: 0.15) : const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, color: Colors.orange),
                  const SizedBox(width: 12),
                  Text(
                    'Bu dönem için veri bulunamadı.',
                    style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.orange[300] : const Color(0xFFE65100)),
                  ),
                ],
              ),
            ),
          ),
        
        if (totalEnergyReport > 0 || totalPowerReport > 0) ...[
          if (reportLimitReached)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF3E2723) : const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.orange.shade400, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.orange.shade800, size: 28),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Veri Sınırına Ulaşıldı',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: isDark ? Colors.orange.shade200 : Colors.orange.shade900,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Maksimum $kMaxReportRecords kayıt güvenlik sınırına ulaşıldı. Sonuçlar eksik olabilir.',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.orange.shade300 : const Color(0xFFE65100),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (MediaQuery.of(context).size.width > 850)
            Row(
              children: [
                Expanded(
                  child: FadeSlide(
                    delay: const Duration(milliseconds: 100),
                    child: _bigStatCard(
                      label: 'ORTALAMA GÜÇ',
                      numericValue: totalPowerReport,
                      unit: 'W',
                      icon: Icons.bolt_rounded,
                      color: kPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: FadeSlide(
                    delay: const Duration(milliseconds: 200),
                    child: _bigStatCard(
                      label: 'TOPLAM ENERJİ',
                      numericValue: totalEnergyReport,
                      unit: 'kWh',
                      icon: Icons.bolt_rounded,
                      color: kPrimary,
                      decimalPlaces: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: FadeSlide(
                    delay: const Duration(milliseconds: 300),
                    child: _bigStatCard(
                      label: 'TAHMİNİ GELİR',
                      numericValue: totalIncomeReport,
                      unit: 'TL',
                      icon: Icons.payments_rounded,
                      color: Colors.orange.shade700,
                      decimalPlaces: 2,
                    ),
                  ),
                ),
              ],
            )
          else
            Column(
              children: [
                FadeSlide(
                  delay: const Duration(milliseconds: 100),
                  child: _bigStatCard(
                    label: 'ORTALAMA GÜÇ',
                    numericValue: totalPowerReport,
                    unit: 'W',
                    icon: Icons.bolt_rounded,
                    color: kPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                FadeSlide(
                  delay: const Duration(milliseconds: 200),
                  child: _bigStatCard(
                    label: 'TOPLAM ENERJİ',
                    numericValue: totalEnergyReport,
                    unit: 'kWh',
                    icon: Icons.bolt_rounded,
                    color: kPrimary,
                    decimalPlaces: 2,
                  ),
                ),
                const SizedBox(height: 16),
                FadeSlide(
                  delay: const Duration(milliseconds: 300),
                  child: _bigStatCard(
                    label: 'TAHMİNİ GELİR',
                    numericValue: totalIncomeReport,
                    unit: 'TL',
                    icon: Icons.payments_rounded,
                    color: Colors.orange.shade700,
                    decimalPlaces: 2,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _downloadPdfReport,
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('PDF Olarak İndir'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kPrimary,
                side: const BorderSide(color: kPrimary),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ],
        const SizedBox(height: 28),
        _excelExportCard(),
      ],
    );
  }

  Widget _excelExportCard() {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.table_chart_rounded, color: kPrimary, size: 24),
              const SizedBox(width: 12),
              Text(
                'Excel Dışa Aktar',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: kTextDark),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Başlangıç', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => _selectExcelDate(true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today, size: 16, color: kPrimary),
                            const SizedBox(width: 8),
                            Text(_formatDateOnly(excelStartDate), style: const TextStyle(fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Bitiş', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => _selectExcelDate(false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today, size: 16, color: kPrimary),
                            const SizedBox(width: 8),
                            Text(_formatDateOnly(excelEndDate), style: const TextStyle(fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (excelErrorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(excelErrorMessage!, style: const TextStyle(color: Colors.red, fontSize: 13)),
            ),
          ScaleButton(
            onTap: isExportingExcel ? null : _exportToExcel,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: isExportingExcel ? Colors.grey : kPrimary,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  isExportingExcel 
                      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.download_rounded, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    isExportingExcel ? 'Hazırlanıyor...' : 'Excel Olarak İndir',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _selectExcelDate(bool isStart) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: isStart ? excelStartDate : excelEndDate,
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
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        if (isStart) {
          excelStartDate = picked;
          if (excelEndDate.isBefore(excelStartDate)) excelEndDate = excelStartDate;
        } else {
          excelEndDate = picked;
          if (excelStartDate.isAfter(excelEndDate)) excelStartDate = excelEndDate;
        }
      });
    }
  }

  /// Çoklu ölçümler için blok tabanlı güç ve enerji hesaplayıcı.
  static Map<String, double> calculateSummaryEnergy(
    Iterable<Map<String, dynamic>> rawDocs, {
    double birimFiyat = kBirimFiyat,
  }) {
    return SolarRepository.calculateSummaryEnergy(rawDocs, birimFiyat: birimFiyat);
  }

  Future<void> _exportToExcel() async {
    setState(() {
      isExportingExcel = true;
      excelErrorMessage = null;
    });

    try {
      final start = DateTime(excelStartDate.year, excelStartDate.month, excelStartDate.day, 0, 0, 0);
      final end = DateTime(excelEndDate.year, excelEndDate.month, excelEndDate.day, 23, 59, 59);

      // Tip henüz tespit edilmemişse önce tespit et.
      if (_repository.dbUsesIntTimestamp == null) await _repository.detectTimestampType();

      final snapshot = await FirebaseFirestore.instance
          .collection('sensorVerisi')
          .doc('olcumler')
          .collection('dakikalik')
          .where('zaman_damgasi', isGreaterThanOrEqualTo: _repository.getZdQueryValue(start))
          .where('zaman_damgasi', isLessThanOrEqualTo: _repository.getZdQueryValue(end))
          .orderBy('zaman_damgasi')
          .get();

      if (snapshot.docs.isEmpty) {
        if (!mounted) return;
        setState(() {
          isExportingExcel = false;
          excelErrorMessage = 'Seçilen tarih aralığında veri bulunamadı.';
        });
        return;
      }

      var excel = Excel.createExcel();
      Sheet sheetObject = excel['Solar_Veriler'];
      excel.delete('Sheet1');

      // Header
      List<String> headers = [
        'Tarih', 'Saat', 'Ortam Sıcaklığı', 'Ortam Nemi', 'Panel Sıcaklığı', 
        'Panel Akımı (A)', 'Panel Gerilimi (V)', 'Işınım (W/m²)', 'Güç (W)', 'Enerji (kWh)'
      ];
      sheetObject.appendRow(headers.map((e) => TextCellValue(e)).toList());

      // Firestore orderBy('zaman_damgasi') ile sıralı geldiği için doğrudan ekliyoruz
      for (int i = 0; i < snapshot.docs.length; i++) {
        final data = snapshot.docs[i].data();
        DateTime dt = _parseZdToDateTime(data['zaman_damgasi']);
        double akim = (data['akim'] ?? 0).toDouble();
        double gerilim = (data['gerilim'] ?? 0).toDouble();
        double guc = (data['uretim'] ?? data['guc'] ?? (akim * gerilim)).toDouble();

        double enerji;
        if (data['enerji_kwh'] != null) {
          enerji = (data['enerji_kwh'] as num).toDouble();
        } else {
          // Satırın temsil ettiği gerçek süreyi bir sonraki kayıtla farkından hesapla
          double durationMin = kMeasurementIntervalMinutes.toDouble();
          if (i + 1 < snapshot.docs.length) {
            final nextDt = _parseZdToDateTime(snapshot.docs[i + 1].data()['zaman_damgasi']);
            final diffMins = nextDt.difference(dt).inSeconds / 60.0;
            // Makul süre aralığında (kesinti/gece boşluğu değilse) gerçek süreyi kullan
            if (diffMins > 0 && diffMins <= kMeasurementIntervalMinutes * kGapThresholdMultiplier) {
              durationMin = diffMins;
            }
          }
          enerji = SolarRepository.calculateSingleRecordEnergyKwh(guc, durationMin);
        }

        sheetObject.appendRow([
          TextCellValue(_formatDateOnly(dt)),
          TextCellValue(_formatTimeOnly(dt)),
          DoubleCellValue((data['ortam_sicaklik'] ?? 0).toDouble()),
          DoubleCellValue((data['ortam_nem'] ?? 0).toDouble()),
          DoubleCellValue((data['panel_sicaklik'] ?? 0).toDouble()),
          DoubleCellValue(akim),
          DoubleCellValue(gerilim),
          DoubleCellValue((data['isinim'] ?? 0).toDouble()),
          DoubleCellValue(guc),
          DoubleCellValue(enerji),
        ]);
      }

      var fileBytes = excel.save();
      if (fileBytes != null) {
        final String fileName = 'solar_veriler_${excelStartDate.year}-${excelStartDate.month}-${excelStartDate.day}_${excelEndDate.year}-${excelEndDate.month}-${excelEndDate.day}.xlsx';
        
        if (kIsWeb) {
          // Web için excel paketi save(fileName: ...) ile otomatik indirme tetikler
          excel.save(fileName: fileName);
          setState(() {
            isExportingExcel = false;
            excelErrorMessage = null;
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Excel dosyası indirildi.')),
            );
          }
          return;
        }

        // Android/Mobil için dosya sistemine kaydet ve aç
        final directory = await getApplicationDocumentsDirectory();
        if (!mounted) return;
        final path = '${directory.path}/$fileName';
        final file = File(path);
        await file.writeAsBytes(fileBytes);
        if (!mounted) return;
        await OpenFilex.open(path);
      }

      if (!mounted) return;
      setState(() => isExportingExcel = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        isExportingExcel = false;
        excelErrorMessage = 'Excel oluşturulurken hata: ${e.toString()}';
      });
    }
  }

  Widget _buildReportDropdown({required String label, required String value, required List<String> options, required Function(String?) onChanged}) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
              items: options.map((e) => DropdownMenuItem(
                value: e, 
                child: Text(e, style: TextStyle(color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238))),
              )).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _calculateReport() async {
    setState(() {
      isCalculatingReport = true;
      reportErrorMessage = null;
      reportHasData = true;
      reportLimitReached = false;
      totalPowerReport = 0;
      totalEnergyReport = 0;
      totalIncomeReport = 0;
    });

    try {
      final now = DateTime.now();
      bool isFuture = false;
      if (selectedReportType == ReportType.aylik) {
        if (reportYear > now.year || (reportYear == now.year && reportMonth > now.month)) {
          isFuture = true;
        }
      } else if (selectedReportType == ReportType.yillik) {
        if (reportYear > now.year) {
          isFuture = true;
        }
      } else if (selectedReportType == ReportType.mevsimlik) {
        if (reportYear > now.year) {
          isFuture = true;
        } else if (reportYear == now.year) {
          if (seasons.indexOf(selectedSeason) > seasons.indexOf(_getCurrentSeason())) {
            isFuture = true;
          }
        }
      }

      if (isFuture) {
        setState(() => isCalculatingReport = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Gelecek dönemler için rapor oluşturulamaz.')),
          );
        }
        return;
      }

      // Büyük sorgularda kullanıcıyı bilgilendir
      if (selectedReportType == ReportType.yillik || selectedReportType == ReportType.mevsimlik) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Geniş dönem raporu hesaplanıyor. Lütfen bekleyin...'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      }

      DateTime start;
      DateTime end;

      if (selectedReportType == ReportType.aylik) {
        start = DateTime(reportYear, reportMonth, 1);
        end = DateTime(reportYear, reportMonth + 1, 0, 23, 59, 59);
      } else if (selectedReportType == ReportType.yillik) {
        start = DateTime(reportYear, 1, 1);
        end = DateTime(reportYear, 12, 31, 23, 59, 59);
      } else {
        // Mevsimlik
        int startMonth = 1;
        int endMonth = 1;
        if (selectedSeason == SeasonType.ilkbahar) {
          startMonth = 3;
          endMonth = 5;
        } else if (selectedSeason == SeasonType.yaz) {
          startMonth = 6;
          endMonth = 8;
        } else if (selectedSeason == SeasonType.sonbahar) {
          startMonth = 9;
          endMonth = 11;
        } else {
          startMonth = 12;
          endMonth = 2;
        }

        if (selectedSeason == SeasonType.kis) {
          start = DateTime(reportYear - 1, 12, 1);
          // Artık yıla duyarlı: Mart 1'den 1 saniye öncesi (Şubat 28 veya 29 23:59:59)
          end = DateTime(reportYear, 3, 1).subtract(const Duration(seconds: 1));
        } else {
          start = DateTime(reportYear, startMonth, 1);
          end = DateTime(reportYear, endMonth + 1, 0, 23, 59, 59);
        }
      }

      // Tip henüz tespit edilmemişse önce tespit et.
      if (_repository.dbUsesIntTimestamp == null) await _repository.detectTimestampType();

      // =========================================================================
      // MİMARİ NOT / DAHA İYİ ÇÖZÜM ÖNERİSİ:
      // Mevcut yapıda yıllık veya mevsimlik raporlar doğrudan 'dakikalik' koleksiyonundan
      // çekilmektedir. Bu durum veritabanı büyüdüğünde yüzbinlerce belge okumasına,
      // yüksek Firestore maliyetine ve istemci tarafında bellek baskısına yol açar.
      // 
      // DAHA İYİ ÇÖZÜM ("gunluk_ozet" koleksiyonu):
      // Cloud Functions üzerinde her gece 00:05'te çalışan bir cron fonksiyonu (scheduled function)
      // önceki günün dakikalık verilerini özetleyip tek bir 'gunluk_ozet/{YYYY-MM-DD}' belgesine
      // { toplam_enerji_kwh, ortalama_guc_w, min_guc, max_guc } alanlarıyla yazmalıdır.
      // Böylece yıllık raporlarda 525.600 dakika yerine yalnızca 365 gün özeti okunarak
      // maliyet ve ağ gecikmesi %99.9 oranında azaltılır.
      // =========================================================================

      // Büyük sorguları Firestore'dan güvenle çekmek için sayfalanmış sorgu (limit + startAfterDocument)
      const int pageSize = 500;
      DocumentSnapshot<Map<String, dynamic>>? lastDocument;
      final List<Map<String, dynamic>> allDocs = [];

      while (true) {
        Query<Map<String, dynamic>> query = FirebaseFirestore.instance
            .collection('sensorVerisi')
            .doc('olcumler')
            .collection('dakikalik')
            .where('zaman_damgasi', isGreaterThanOrEqualTo: _repository.getZdQueryValue(start))
            .where('zaman_damgasi', isLessThanOrEqualTo: _repository.getZdQueryValue(end))
            .orderBy('zaman_damgasi')
            .limit(pageSize);

        if (lastDocument != null) {
          query = query.startAfterDocument(lastDocument);
        }

        final QuerySnapshot<Map<String, dynamic>> pageSnapshot = await query.get();
        if (pageSnapshot.docs.isEmpty) break;

        allDocs.addAll(pageSnapshot.docs.map((doc) => doc.data()));
        lastDocument = pageSnapshot.docs.last;

        // Son sayfaya ulaşıldıysa döngüyü sonlandır
        if (pageSnapshot.docs.length < pageSize) break;

        // Aşırı bellek kullanımını önlemek için güvenlik eşiği (kMaxReportRecords kayıt)
        if (allDocs.length >= kMaxReportRecords) {
          reportLimitReached = true;
          debugPrint("Raporlama güvenli maksimum okuma sınırına ulaşıldı ($kMaxReportRecords kayıt).");
          break;
        }
      }

      if (reportLimitReached && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Veri sınırına ulaşıldı, sonuçlar eksik olabilir.'),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 4),
          ),
        );
      }

      if (allDocs.isEmpty) {
        if (!mounted) return;
        setState(() {
          reportHasData = false;
          totalPowerReport = 0;
          totalEnergyReport = 0;
          totalIncomeReport = 0;
          isCalculatingReport = false;
        });
        return;
      }

      // Ortak enerji ve güç hesaplama fonksiyonu (10 dakikalık bloklama ile doğru kWh hesabı)
      final reportSummary = calculateSummaryEnergy(
        allDocs,
        birimFiyat: kBirimFiyat,
      );

      if (!mounted) return;
      setState(() {
        totalPowerReport = reportSummary['avgPower'] ?? 0;
        totalEnergyReport = reportSummary['totalEnergy'] ?? 0;
        totalIncomeReport = reportSummary['totalIncome'] ?? 0;
        isCalculatingReport = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        isCalculatingReport = false;
        reportErrorMessage = 'Hata: ${e.toString()}';
      });
    }
  }

  Future<void> _downloadPdfReport() async {
    try {
      final pdf = pw.Document();
      final fontData = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
      final boldFontData = await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
      final font = pw.Font.ttf(fontData);
      final boldFont = pw.Font.ttf(boldFontData);

      String titleText = 'Güneş Enerjisi Üretim Raporu';
      String range = '';
      if (selectedReportType == ReportType.aylik) {
        range = '${months[reportMonth - 1]} $reportYear';
      } else if (selectedReportType == ReportType.mevsimlik) {
        range = '$selectedSeason $reportYear';
      } else {
        range = '$reportYear Yılı';
      }

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (pw.Context context) {
            return pw.Padding(
              padding: const pw.EdgeInsets.all(32),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(titleText, style: pw.TextStyle(font: boldFont, fontSize: 24, color: PdfColors.teal700)),
                  pw.SizedBox(height: 10),
                  pw.Divider(color: PdfColors.teal),
                  pw.SizedBox(height: 20),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Rapor Tipi:', style: pw.TextStyle(font: boldFont)),
                          pw.Text(selectedReportType, style: pw.TextStyle(font: font)),
                        ],
                      ),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Dönem:', style: pw.TextStyle(font: boldFont)),
                          pw.Text(range, style: pw.TextStyle(font: font)),
                        ],
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 40),
                  pw.Container(
                    padding: const pw.EdgeInsets.all(20),
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.teal50,
                      borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
                    ),
                    child: pw.Column(
                      children: [
                        _pdfRow('Ortalama Güç:', '${totalPowerReport.toStringAsFixed(1)} W', font, boldFont),
                        pw.SizedBox(height: 10),
                        _pdfRow('Toplam Enerji Üretimi:', '${totalEnergyReport.toStringAsFixed(2)} kWh', font, boldFont),
                        pw.SizedBox(height: 10),
                        _pdfRow('Tahmini Toplam Gelir:', '${totalIncomeReport.toStringAsFixed(2)} TL', font, boldFont),
                      ],
                    ),
                  ),
                  if (reportLimitReached) ...[
                    pw.SizedBox(height: 12),
                    pw.Text('Uyarı: Veri sınırına ulaşıldı ($kMaxReportRecords kayıt), sonuçlar eksik olabilir.',
                        style: pw.TextStyle(font: font, fontSize: 10, color: PdfColors.orange800)),
                  ],
                  pw.Spacer(),
                  pw.Divider(),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Oluşturulma Tarihi: ${_formatDateOnly(DateTime.now())}', style: pw.TextStyle(font: font, fontSize: 10, color: PdfColors.grey700)),
                      pw.Text('Solar Takip Dashboard', style: pw.TextStyle(font: font, fontSize: 10, color: PdfColors.grey700)),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      );

      final String safeDate = DateTime.now().millisecondsSinceEpoch.toString();
      final String safeType = _toPdfSafeString(selectedReportType).toLowerCase();
      final String fileName = 'solar_rapor_${safeType}_$safeDate.pdf';

      if (kIsWeb) {
        await Printing.layoutPdf(
          onLayout: (PdfPageFormat format) async => pdf.save(),
          name: fileName,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('PDF yazdırma / indirme başlatıldı.')),
          );
        }
        return;
      }

      final dir = await getApplicationDocumentsDirectory();
      if (!mounted) return;
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(await pdf.save());
      if (!mounted) return;

      await OpenFilex.open(file.path);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF oluşturuldu ve açılıyor.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF oluşturulamadı: $e')),
        );
      }
    }
  }

  String _toPdfSafeString(String text) {
    return text
        .replaceAll('ı', 'i')
        .replaceAll('İ', 'I')
        .replaceAll('ş', 's')
        .replaceAll('Ş', 'S')
        .replaceAll('ğ', 'g')
        .replaceAll('Ğ', 'G')
        .replaceAll('ü', 'u')
        .replaceAll('Ü', 'U')
        .replaceAll('ö', 'o')
        .replaceAll('Ö', 'O')
        .replaceAll('ç', 'c')
        .replaceAll('Ç', 'C');
  }

  String _getCurrentSeason() {
    int month = DateTime.now().month;
    if (month >= 3 && month <= 5) return SeasonType.ilkbahar;
    if (month >= 6 && month <= 8) return SeasonType.yaz;
    if (month >= 9 && month <= 11) return SeasonType.sonbahar;
    return SeasonType.kis;
  }

  pw.Widget _pdfRow(String label, String value, pw.Font font, pw.Font boldFont) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: pw.TextStyle(font: font, fontSize: 14)),
        pw.Text(value, style: pw.TextStyle(font: boldFont, fontSize: 16, color: PdfColors.teal900)),
      ],
    );
  }
}

/// Navigation bar öğelerini tutan basit yardımcı veri sınıfı.
class _NavItem {
  final IconData icon;
  final String label;
  const _NavItem({required this.icon, required this.label});
}