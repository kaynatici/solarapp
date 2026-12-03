import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/panel.dart';
import '../services/auth_service.dart';
import '../services/fcm_service.dart';
import '../services/panel_paths.dart';
import '../services/panel_repository.dart';
import '../services/solar_repository.dart';
import '../widgets/add_device_dialog.dart';
import 'access_pending_page.dart';
import 'solar_dashboard_page.dart';

/// Kullanıcının Firestore 'kullanicilar/{uid}' belgesindeki 'yetkili' alanını
/// ve en az bir panele üye olup olmadığını kontrol eden, aktif paneli ve
/// oturum düzeyindeki FCM servisini yöneten bekçi (gate) widget'ı.
class AuthGate extends StatefulWidget {
  final User user;
  final FirebaseFirestore? firestore;
  final PanelRepository? panelRepository;
  final FcmService? fcmService;
  final Future<Map<String, dynamic>?> Function(String uid)? userDocFetcher;
  final Future<void> Function(String uid, Map<String, dynamic> data)? userDocCreator;
  final AuthService? authService;

  const AuthGate({
    super.key,
    required this.user,
    this.firestore,
    this.panelRepository,
    this.fcmService,
    this.userDocFetcher,
    this.userDocCreator,
    this.authService,
  });

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _isLoading = true;
  bool _isAuthorized = false;
  String? _errorMessage;

  List<Panel> _userPanels = const [];
  Panel? _selectedPanel;
  FcmService? _sessionFcmService;

  FirebaseFirestore get _firestore => widget.firestore ?? FirebaseFirestore.instance;
  late final PanelRepository _panelRepo = widget.panelRepository ?? PanelRepository(firestore: _firestore);

  @override
  void initState() {
    super.initState();
    _sessionFcmService = widget.fcmService;
    _checkAuthorization();
  }

  @override
  void didUpdateWidget(covariant AuthGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      _sessionFcmService?.detachNavigation();
      _sessionFcmService?.cancelSubscriptions();
      _sessionFcmService = widget.fcmService;
      _checkAuthorization();
    }
  }

  @override
  void dispose() {
    _sessionFcmService?.detachNavigation();
    _sessionFcmService?.cancelSubscriptions();
    super.dispose();
  }

  Future<void> _checkAuthorization() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // 1. Kullanıcı belgesini oku
      Map<String, dynamic>? data;
      bool docExists = false;

      if (widget.userDocFetcher != null) {
        try {
          data = await widget.userDocFetcher!(widget.user.uid);
          docExists = data != null;
        } catch (e) {
          debugPrint("AuthGate kullanici belgesi okuma hatası: $e");
          if (!mounted) return;
          setState(() {
            _errorMessage = e.toString();
            _isLoading = false;
          });
          return;
        }
      } else {
        try {
          final doc = await _firestore
              .collection('kullanicilar')
              .doc(widget.user.uid)
              .get();
          docExists = doc.exists;
          data = doc.data();
        } catch (e) {
          debugPrint("AuthGate kullanici belgesi okuma hatası: $e");
          if (!mounted) return;
          setState(() {
            _errorMessage = e.toString();
            _isLoading = false;
          });
          return;
        }
      }

      if (!mounted) return;

      if (!docExists) {
        // Belge yokken yönetici bekleyen kullanıcıyı görüp onaylayabilsin
        // diye {email, olusturmaTarihi} ile ilk kayıt oluşturulur.
        // 'yetkili' alanı ASLA gönderilmez; hata oluşsa bile yutulur.
        try {
          if (widget.userDocCreator != null) {
            await widget.userDocCreator!(widget.user.uid, {
              'email': widget.user.email ?? '',
              'olusturmaTarihi': FieldValue.serverTimestamp(),
            });
          } else {
            await _firestore.collection('kullanicilar').doc(widget.user.uid).set({
              'email': widget.user.email ?? '',
              'olusturmaTarihi': FieldValue.serverTimestamp(),
            });
          }
        } catch (e) {
          debugPrint("İlk kullanıcı belgesi oluşturma hatası (yutuldu): $e");
        }

        // Belge yeni oluşturulduğunda kullanıcı henüz yetkili değildir
        if (!mounted) return;
        setState(() {
          _isAuthorized = false;
          _isLoading = false;
        });
        return;
      }

      final isAuth = data != null && data['yetkili'] == true;

      if (!isAuth) {
        if (!mounted) return;
        setState(() {
          _isAuthorized = false;
          _isLoading = false;
        });
        return;
      }

      // 2. Kullanıcı yetkili ise üye olduğu panelleri çek
      final prefs = await SharedPreferences.getInstance();
      List<Panel> panels = [];

      try {
        panels = await _panelRepo.fetchPanelsForUser(widget.user.uid);
        // Başarılı sorguyu önbelleğe yaz (kullanıcı izolasyonu: cached_user_panels_<uid>)
        await _panelRepo.saveCachedPanels(prefs, widget.user.uid, panels);
      } catch (e) {
        final String? code = (e is FirebaseException) ? e.code : null;
        debugPrint("AuthGate panel sorgusu hatası ($code): $e");

        if (code == 'unavailable' || code == 'deadline-exceeded') {
          final cached = _panelRepo.getCachedPanels(prefs, widget.user.uid);
          if (cached.isNotEmpty) {
            panels = cached;
          } else {
            // Ağ hatası ve önbellek de yoksa: hata ekranı + Tekrar Dene
            if (!mounted) return;
            setState(() {
              _errorMessage = e.toString();
              _isLoading = false;
            });
            return;
          }
        } else if (code == 'permission-denied') {
          // Yetki reddedildi: önbellek silinir ve kesinlikle kullanılmaz
          await _panelRepo.clearCachedPanels(prefs, widget.user.uid);
          if (!mounted) return;
          setState(() {
            _errorMessage = e.toString();
            _isLoading = false;
          });
          return;
        } else {
          // Bilinmeyen veya diğer hata: önbellek kullanılmaz, hata ekranı gösterilir
          if (!mounted) return;
          setState(() {
            _errorMessage = e.toString();
            _isLoading = false;
          });
          return;
        }
      }

      if (!mounted) return;

      // Kullanıcının hiç paneli yoksa onay bekliyor ekranı gösterilir
      if (panels.isEmpty) {
        setState(() {
          _isAuthorized = false;
          _userPanels = const [];
          _selectedPanel = null;
          _isLoading = false;
        });
        return;
      }

      // 3. Aktif paneli belirle (kayıtlı panel yoksa/silinmişse fallback)
      final savedId = _panelRepo.getSelectedPanelId(prefs);
      final activePanel = PanelRepository.resolveActivePanel(
        userPanels: panels,
        savedPanelId: savedId,
      )!;

      if (savedId != activePanel.id) {
        await _panelRepo.setSelectedPanelId(prefs, activePanel.id);
      }

      // 4. FCM Kurulumu (YALNIZCA kullanıcı yetkili ve en az bir paneli olduğunda bir kez çalışır)
      _sessionFcmService ??= FcmService(
        repository: SolarRepository(firestore: _firestore, paths: PanelPaths(activePanel)),
      );
      _sessionFcmService!.setupFCM();

      if (!mounted) return;

      setState(() {
        _isAuthorized = true;
        _userPanels = panels;
        _selectedPanel = activePanel;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _addDevice() async {
    final added = await showAddDeviceDialog(context, authService: widget.authService);
    if (added && mounted) await _checkAuthorization();
  }

  String get _displayName => AuthService.displayName(widget.user.email);

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF00897B)),
        ),
      );
    }

    if (_errorMessage != null) {
      return AccessPendingPage(
        email: _displayName,
        errorMessage: _errorMessage,
        onRecheck: _checkAuthorization,
        onLogout: () => FirebaseAuth.instance.signOut(),
      );
    }

    if (_isAuthorized && _selectedPanel != null) {
      return SolarDashboardPage(
        key: ValueKey(_selectedPanel!.id),
        panel: _selectedPanel!,
        userPanels: _userPanels,
        fcmService: _sessionFcmService,
        onAddDevice: _addDevice,
        onPanelChanged: (newPanel) async {
          final prefs = await SharedPreferences.getInstance();
          await _panelRepo.setSelectedPanelId(prefs, newPanel.id);
          if (mounted) {
            setState(() {
              _selectedPanel = newPanel;
            });
          }
        },
      );
    }

    return AccessPendingPage(
      email: _displayName,
      onRecheck: _checkAuthorization,
      onAddDevice: _addDevice,
      onLogout: () => FirebaseAuth.instance.signOut(),
    );
  }
}
