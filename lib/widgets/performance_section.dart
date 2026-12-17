import 'dart:async';

import 'package:flutter/material.dart';

import '../models/expected_production.dart';
import '../models/performance.dart';
import '../models/report_constants.dart' show panelWallClock;
import 'performance_card.dart';

/// Verim kartını besler: panel belgesini dinler, saatlik özetleri düzenli
/// aralıklarla [loadHours] ile yeniler (Spark planında hesap uygulamadadır).
class PerformanceSection extends StatefulWidget {
  final Stream<Map<String, dynamic>?> panelDocStream;
  final Future<List<HourSummary>> Function(Map<String, dynamic>? panelDoc) loadHours;
  final Future<void> Function()? onResetCalibration;
  final Duration refreshInterval;
  final bool showLowWarning;

  const PerformanceSection({
    super.key,
    required this.panelDocStream,
    required this.loadHours,
    this.onResetCalibration,
    this.refreshInterval = const Duration(minutes: 10),
    this.showLowWarning = true,
  });

  @override
  State<PerformanceSection> createState() => _PerformanceSectionState();
}

class _PerformanceSectionState extends State<PerformanceSection> {
  StreamSubscription<Map<String, dynamic>?>? _sub;
  Timer? _timer;
  Map<String, dynamic>? _panelDoc;
  bool _gotPanel = false;
  List<HourSummary> _hours = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.panelDocStream.listen((doc) {
      if (!mounted) return;
      final first = !_gotPanel;
      setState(() {
        _panelDoc = doc;
        _gotPanel = true;
      });
      if (first) _refresh();
    }, onError: (Object e) => debugPrint('Panel belgesi dinlenemedi: $e'));
    _timer = Timer.periodic(widget.refreshInterval, (_) => _refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || !_gotPanel) return;
    _busy = true;
    try {
      final hours = await widget.loadHours(_panelDoc);
      if (mounted) setState(() => _hours = hours);
    } catch (e) {
      debugPrint('Verim verisi yüklenemedi: $e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _reset() async {
    await widget.onResetCalibration!();
    // Kalibrasyon başlangıcı değişti: panel belgesinin güncellenmesini bekleyip yeniden say
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final state = PerformanceState.from(_panelDoc, _hours, today: panelWallClock(DateTime.now()));
    return PerformanceCard(
      state: state,
      showLowWarning: widget.showLowWarning,
      onResetCalibration: widget.onResetCalibration == null ? null : _reset,
    );
  }
}
