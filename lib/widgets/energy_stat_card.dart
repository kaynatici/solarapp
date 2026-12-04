import 'dart:async';
import 'package:flutter/material.dart';

import '../models/solar_data.dart';
import '../utils/energy_resolver.dart';
import '../utils/unit_format.dart';
import 'big_stat_card.dart';

/// Saatlik üretilen enerji kartını saran ve saat başında (+1 sn) tek seferlik
/// [Timer] ile değeri otomatik olarak tazeleyen stateful bileşen.
class EnergyStatCard extends StatefulWidget {
  final double? value;
  final DateTime? bucket;
  final List<SolarData?> history;
  final DateTime Function()? clock;
  final Color color;

  const EnergyStatCard({
    super.key,
    this.value,
    this.bucket,
    this.history = const [],
    this.clock,
    this.color = const Color(0xFF00897B),
  });

  @override
  State<EnergyStatCard> createState() => _EnergyStatCardState();
}

class _EnergyStatCardState extends State<EnergyStatCard> {
  Timer? _timer;
  double? _displayValue;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _recalculate();
    _scheduleNextHourTimer();
  }

  @override
  void didUpdateWidget(covariant EnergyStatCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value ||
        oldWidget.bucket != widget.bucket ||
        oldWidget.history != widget.history ||
        oldWidget.clock != widget.clock) {
      _recalculate();
      _scheduleNextHourTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _recalculate() {
    final now = _now;
    if (widget.bucket != null || widget.history.isNotEmpty) {
      _displayValue = resolveHourlyEnergy(
        docValue: widget.value,
        docBucket: widget.bucket,
        history: widget.history,
        now: now,
      );
    } else {
      // Eğer bucket ve history verilmemişse (doğrudan değer testleri vb.),
      // doğrudan verilen value kullanılır.
      _displayValue = widget.value;
    }
  }

  void _scheduleNextHourTimer() {
    _timer?.cancel();
    final now = _now;
    final nextHour = DateTime(now.year, now.month, now.day, now.hour + 1, 0, 0);
    final diff = nextHour.difference(now) + const Duration(seconds: 1);
    final delay = diff.isNegative ? const Duration(seconds: 1) : diff;

    _timer = Timer(delay, () {
      if (!mounted) return;
      setState(() {
        _recalculate();
      });
      _scheduleNextHourTimer();
    });
  }

  @override
  Widget build(BuildContext context) {
    final v = _displayValue;
    final e = v == null ? const DisplayQuantity(0, 'kWh', 3) : energyDisplay(v, kwhDecimals: 3);
    return BigStatCard(
      label: 'ÜRETİLEN ENERJİ',
      numericValue: v == null ? null : e.value,
      unit: e.unit,
      icon: Icons.energy_savings_leaf_rounded,
      color: widget.color,
      decimalPlaces: e.decimals,
    );
  }
}
