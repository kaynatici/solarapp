import 'dart:async';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/chart_config.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';
import '../services/live_series_service.dart';
import '../utils/chart_utils.dart';

/// Parmak (veya fare) grafiğin üzerindeyken true: bu sürede zaman ekseni kaymaz.
/// Bırakınca, bir noktanın üstünde bırakılsa bile, false olur.
bool isTouchHolding(FlTouchEvent event) =>
    event is FlTapDownEvent ||
    event is FlPanDownEvent ||
    event is FlPanStartEvent ||
    event is FlPanUpdateEvent ||
    event is FlLongPressStart ||
    event is FlLongPressMoveUpdate ||
    event is FlPointerHoverEvent;

class LiveChartCard extends StatefulWidget {
  final ChartConfig config;
  final LiveSeriesService liveService;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onDeleteTap;
  final ValueChanged<String>? onWindowChanged;
  final bool canDelete;
  final bool isVisible;

  const LiveChartCard({
    super.key,
    required this.config,
    required this.liveService,
    this.onSettingsTap,
    this.onDeleteTap,
    this.onWindowChanged,
    this.canDelete = false,
    this.isVisible = true,
  });

  @override
  State<LiveChartCard> createState() => _LiveChartCardState();
}

class _LiveChartCardState extends State<LiveChartCard> with SingleTickerProviderStateMixin {
  Timer? _tickingTimer;
  DateTime _currentNow = DateTime.now();
  bool _isInteracting = false;

  // Y ekseni yumuşatma (histerezis) sınırları
  double? _cachedMinY;
  double? _cachedMaxY;

  // Canlı rozeti nabız animasyonu
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    widget.liveService.addListener(_onServiceUpdate);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.35, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _startTickingTimer();
  }

  @override
  void didUpdateWidget(covariant LiveChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.liveService != widget.liveService) {
      oldWidget.liveService.removeListener(_onServiceUpdate);
      widget.liveService.addListener(_onServiceUpdate);
    }
    if (oldWidget.isVisible != widget.isVisible) {
      if (widget.isVisible) {
        _startTickingTimer();
      } else {
        _tickingTimer?.cancel();
      }
    }
    if (oldWidget.config.timeWindow != widget.config.timeWindow) {
      _startTickingTimer();
    }
  }

  @override
  void dispose() {
    widget.liveService.removeListener(_onServiceUpdate);
    _tickingTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  void _onServiceUpdate() {
    if (mounted) {
      setState(() {});
    }
  }

  void _startTickingTimer() {
    _tickingTimer?.cancel();
    if (!widget.isVisible) return;

    Duration tickInterval;
    switch (widget.config.timeWindow) {
      case '15dk':
        tickInterval = const Duration(seconds: 1);
        break;
      case '6sa':
        tickInterval = const Duration(seconds: 5);
        break;
      case '24sa':
        tickInterval = const Duration(seconds: 10);
        break;
      case '1sa':
      default:
        tickInterval = const Duration(seconds: 2);
        break;
    }

    _tickingTimer = Timer.periodic(tickInterval, (_) {
      // Kullanıcı grafikle etkileşimde (dokunma/inceleme) iken ekseni dondur
      if (!_isInteracting && mounted) {
        setState(() {
          _currentNow = DateTime.now();
        });
      }
    });
  }

  Duration get _windowDuration => widget.config.windowDuration;

  /// Yalnızca seçili penceredeki ölçümler (+ çizginin kenardan başlaması için bir önceki nokta).
  /// Seyreltme pencere üzerinde yapılır; böylece dar pencerede ayrıntı kaybolmaz.
  List<SolarData> _visibleSeries(List<SolarData> all) {
    if (all.isEmpty) return all;
    final cutoff = _currentNow.subtract(_windowDuration);
    int lo = 0, hi = all.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (all[mid].time.isBefore(cutoff)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo >= all.length) return const [];
    // Zaman ekseninde çizgi pencere kenarından başlasın diye bir önceki nokta da alınır;
    // ilişki (X-Y) grafiğinde ise pencere dışındaki nokta yanıltıcı olur.
    final bool isTimeX = widget.config.xParameter == 'Zaman';
    return all.sublist(isTimeX && lo > 0 ? lo - 1 : lo);
  }

  void _selectWindow(String w) {
    if (widget.config.timeWindow == w) return;
    widget.config.timeWindow = w;
    _cachedMinY = null;
    _cachedMaxY = null;
    widget.liveService.setWindow(widget.config.windowDuration);
    widget.onWindowChanged?.call(w);
    _startTickingTimer();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);
    final Color kSubText = isDark ? const Color(0xFF9E9E9E) : const Color(0xFF757575);

    final visible = _visibleSeries(widget.liveService.series);
    final List<SolarData> dataList = visible.length > 300
        ? ChartUtils.downsampleSeries(visible, targetCount: 280)
        : visible;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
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
          // 1. Başlık, Canlı Rozeti ve Eylemler
          _buildHeader(isDark, kPrimary, kTextDark),
          const SizedBox(height: 12),

          // 2. Zaman Penceresi Seçici & Son Değer Barı
          _buildMetricsAndWindowBar(isDark, kPrimary, kTextDark, kSubText),
          const SizedBox(height: 16),

          // 3. Grafik Alanı veya Yükleniyor / Boş Durum
          AspectRatio(
            aspectRatio: 1.35,
            child: _buildChartContent(dataList, isDark, kPrimary, kSubText),
          ),
          const SizedBox(height: 14),

          // 4. Lejant
          _buildLegend(isDark),
        ],
      ),
    );
  }

  Widget _buildHeader(bool isDark, Color kPrimary, Color kTextDark) {
    String title = widget.config.y1Parameter;
    if (widget.config.y2Parameter != null && widget.config.y2Parameter != 'Yok') {
      title += ' ve ${widget.config.y2Parameter}';
    }
    title += ' / ${widget.config.xParameter}';
    if (widget.config.isNormalized) {
      title = '[Normalize] $title';
    }

    return Row(
      children: [
        // Sol ikon
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF004D40) : const Color(0xFFE0F2F1),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.show_chart_rounded, color: Color(0xFF00897B), size: 20),
        ),
        const SizedBox(width: 12),
        // Başlık
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kTextDark,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 3),
              _buildLiveBadge(),
            ],
          ),
        ),
        // Ayarlar Butonu (Bottom Sheet açar)
        if (widget.onSettingsTap != null)
          IconButton(
            onPressed: widget.onSettingsTap,
            icon: const Icon(Icons.tune_rounded, size: 20),
            tooltip: 'Grafik Ayarları',
            visualDensity: VisualDensity.compact,
            color: isDark ? Colors.grey[300] : Colors.grey[700],
          ),
        // Silme Butonu
        if (widget.canDelete && widget.onDeleteTap != null)
          IconButton(
            onPressed: widget.onDeleteTap,
            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.red),
            tooltip: 'Grafiği Sil',
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }

  Widget _buildLiveBadge() {
    final service = widget.liveService;
    final DateTime now = DateTime.now();
    final SolarData? lastData = service.latestData;

    final panel = service.paths.panel;
    final bool night = isNightMode(lastData, now,
        latitude: panel.konumEnlem, longitude: panel.konumBoylam);
    final bool stale = isDataStale(lastData, now,
        latitude: panel.konumEnlem, longitude: panel.konumBoylam);

    String label = 'Canlı';
    Color badgeColor = const Color(0xFF00897B);

    if (!service.isConnected) {
      label = 'Bağlantı Yok';
      badgeColor = Colors.orange;
    } else if (night) {
      label = 'Gece Modu';
      badgeColor = const Color(0xFF5C6BC0);
    } else if (stale) {
      label = 'Veri Bekleniyor';
      badgeColor = Colors.grey;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FadeTransition(
          opacity: _pulseAnimation,
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: badgeColor,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: badgeColor.withValues(alpha: 0.5),
                  blurRadius: 4,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: badgeColor,
          ),
        ),
        if (lastData != null) ...[
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '· son veri ${ChartUtils.relativeTime(lastData.time, _currentNow)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMetricsAndWindowBar(
    bool isDark,
    Color kPrimary,
    Color kTextDark,
    Color kSubText,
  ) {
    final service = widget.liveService;
    final latest = service.latestData;
    final prev = service.series.length > 1 ? service.series[service.series.length - 2] : null;

    final y1Val = latest != null ? ChartUtils.getValue(latest, widget.config.y1Parameter) : null;
    final y1Prev = prev != null ? ChartUtils.getValue(prev, widget.config.y1Parameter) : null;
    final y1Diff = (y1Val != null && y1Prev != null) ? (y1Val - y1Prev) : null;

    final bool hasY2 = widget.config.y2Parameter != null && widget.config.y2Parameter != 'Yok';
    final y2Val = (hasY2 && latest != null) ? ChartUtils.getValue(latest, widget.config.y2Parameter!) : null;
    final y2Prev = (hasY2 && prev != null) ? ChartUtils.getValue(prev, widget.config.y2Parameter!) : null;
    final y2Diff = (y2Val != null && y2Prev != null) ? (y2Val - y2Prev) : null;
    final y1Change = (y1Val != null && y1Diff != null)
        ? ChartUtils.changeText(y1Diff, y1Val, widget.config.y1Parameter)
        : null;
    final y2Change = (y2Val != null && y2Diff != null)
        ? ChartUtils.changeText(y2Diff, y2Val, widget.config.y2Parameter!)
        : null;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        // Son Değerler ve Trendler (Y1 ve varsa Y2)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (latest != null) ...[
              Text(
                '${widget.config.y1Parameter}: ',
                style: TextStyle(fontSize: 13, color: kSubText, fontWeight: FontWeight.w600),
              ),
              _animatedValue(
                y1Val == null ? 'Veri yok' : ChartUtils.quantity(y1Val, widget.config.y1Parameter).toString(),
                widget.config.y1Color,
                latest.time,
              ),
              if (y1Diff != null && y1Change != null) ...[
                const SizedBox(width: 4),
                Icon(
                  y1Diff >= 0 ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
                  color: y1Diff >= 0 ? Colors.green : Colors.red,
                  size: 20,
                ),
                Text(
                  y1Change,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: y1Diff >= 0 ? Colors.green : Colors.red,
                  ),
                ),
              ],
            ],
            if (hasY2 && latest != null) ...[
              const SizedBox(width: 14),
              Text(
                '${widget.config.y2Parameter}: ',
                style: TextStyle(fontSize: 13, color: kSubText, fontWeight: FontWeight.w600),
              ),
              _animatedValue(
                y2Val == null ? 'Veri yok' : ChartUtils.quantity(y2Val, widget.config.y2Parameter!).toString(),
                widget.config.y2Color ?? Colors.blue,
                latest.time,
              ),
              if (y2Diff != null && y2Change != null) ...[
                const SizedBox(width: 4),
                Icon(
                  y2Diff >= 0 ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
                  color: y2Diff >= 0 ? Colors.green : Colors.red,
                  size: 20,
                ),
                Text(
                  y2Change,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: y2Diff >= 0 ? Colors.green : Colors.red,
                  ),
                ),
              ],
            ],
          ],
        ),

        // Zaman Penceresi Seçicisi (15 dk / 1 sa / 6 sa / 24 sa)
        _buildWindowSelector(isDark, kPrimary),
      ],
    );
  }

  /// Yeni ölçüm gelince değer kısa bir geçişle yenilenir.
  Widget _animatedValue(String text, Color color, DateTime? key) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      child: Text(
        text,
        key: ValueKey('$text-${key?.millisecondsSinceEpoch}'),
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color),
      ),
    );
  }

  Widget _buildWindowSelector(bool isDark, Color kPrimary) {
    const windows = ['15dk', '1sa', '6sa', '24sa'];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: windows.map((w) {
          final bool isSelected = widget.config.timeWindow == w;
          return InkWell(
            onTap: () => _selectWindow(w),
            borderRadius: BorderRadius.circular(9),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: isSelected ? kPrimary : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                w,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? Colors.white : (isDark ? Colors.grey[400] : Colors.grey[700]),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildChartContent(
    List<SolarData> dataList,
    bool isDark,
    Color kPrimary,
    Color kSubText,
  ) {
    if (widget.liveService.isLoading && dataList.isEmpty) {
      return Center(child: CircularProgressIndicator(color: kPrimary));
    }

    if (widget.liveService.errorMessage != null && dataList.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, color: Colors.orange, size: 36),
            const SizedBox(height: 8),
            Text(
              'Bağlantı kesildi veya veri alınamadı',
              style: TextStyle(fontSize: 13, color: kSubText),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => widget.liveService.initialize(initialWindow: _windowDuration),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Tekrar Dene'),
              style: TextButton.styleFrom(foregroundColor: kPrimary),
            ),
          ],
        ),
      );
    }

    if (dataList.isEmpty) {
      final last = widget.liveService.latestData;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hourglass_empty_rounded, color: kSubText, size: 32),
            const SizedBox(height: 8),
            Text(
              last == null
                  ? 'Henüz ölçüm verisi yok'
                  : 'Son ${widget.config.timeWindow} içinde ölçüm yok',
              style: TextStyle(fontSize: 13, color: kSubText, fontWeight: FontWeight.w600),
            ),
            if (last != null) ...[
              const SizedBox(height: 4),
              Text(
                'Son ölçüm ${ChartUtils.relativeTime(last.time, _currentNow)} '
                '(${ChartUtils.formatTimeOnly(last.time)})',
                style: TextStyle(fontSize: 12, color: kSubText),
              ),
              if (widget.config.timeWindow != '24sa')
                TextButton.icon(
                  onPressed: () => _selectWindow('24sa'),
                  icon: const Icon(Icons.zoom_out_map_rounded, size: 16),
                  label: const Text('Son 24 saati göster'),
                  style: TextButton.styleFrom(foregroundColor: kPrimary),
                ),
            ],
          ],
        ),
      );
    }

    // Seçilen sensörlerin hiçbiri bu aralıkta veri göndermediyse boş eksen çizme
    final y2 = widget.config.y2Parameter;
    final params = [widget.config.y1Parameter, if (y2 != null && y2 != 'Yok') y2];
    if (!dataList.any((d) => params.any((p) => ChartUtils.getValue(d, p) != null))) {
      return Center(
        child: Text(
          '${params.join(' ve ')} sensöründen veri gelmiyor',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: kSubText, fontWeight: FontWeight.w600),
        ),
      );
    }

    return LineChart(
      _generateLineChartData(dataList, isDark),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  LineChartData _generateLineChartData(List<SolarData> dataList, bool isDark) {
    final Color gridColor = isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06);
    final Color axisTextColor = isDark ? const Color(0xFFB0B0B0) : const Color(0xFF5F6368);

    final bool isTimeX = widget.config.xParameter == 'Zaman';
    final bool hasY2 = widget.config.y2Parameter != null && widget.config.y2Parameter != 'Yok';

    List<double> y1Raw = [];
    List<double> y2Raw = [];
    List<double> xRaw = [];

    for (final d in dataList) {
      final y1 = ChartUtils.getValue(d, widget.config.y1Parameter);
      if (y1 != null) y1Raw.add(y1);
      if (hasY2) {
        final y2 = ChartUtils.getValue(d, widget.config.y2Parameter!);
        if (y2 != null) y2Raw.add(y2);
      }
      if (!isTimeX) {
        final x = ChartUtils.getValue(d, widget.config.xParameter);
        if (x != null) xRaw.add(x);
      }
    }

    // Min ve Max Y değerleri
    double y1Min = y1Raw.isNotEmpty ? y1Raw.reduce((a, b) => a < b ? a : b) : 0;
    double y1Max = y1Raw.isNotEmpty ? y1Raw.reduce((a, b) => a > b ? a : b) : 0;
    double y2Min = y2Raw.isNotEmpty ? y2Raw.reduce((a, b) => a < b ? a : b) : 0;
    double y2Max = y2Raw.isNotEmpty ? y2Raw.reduce((a, b) => a > b ? a : b) : 0;

    // Farklı birimli Y2, sağda kendi ekseninde çizilir (ör. Güç W + Işınım W/m²)
    final bool dualAxis = hasY2 &&
        !widget.config.isNormalized &&
        ChartUtils.getUnit(widget.config.y1Parameter) != ChartUtils.getUnit(widget.config.y2Parameter!);
    double y2AxisMin = 0, y2AxisMax = 1, y2Step = 1;

    // Y Ekseni Sınırları & Histerezis
    double minY = 0.0;
    double maxY = 1.0;
    double axisStep = 0.2;

    if (widget.config.isNormalized) {
      minY = 0.0;
      maxY = 1.0;
    } else {
      double dataMin = y1Min;
      double dataMax = y1Max;
      if (hasY2 && !dualAxis) {
        if (y2Min < dataMin) dataMin = y2Min;
        if (y2Max > dataMax) dataMax = y2Max;
      }

      double span = (dataMax - dataMin).abs();
      if (span == 0) span = dataMax.abs() > 0 ? dataMax.abs() * 0.2 : 10.0;

      double targetMinY = dataMin - (span * 0.12);
      double targetMaxY = dataMax + (span * 0.12);

      // Histerezis: sınırlar yalnızca veriler mevcut ekseni aştığında veya
      // eksen veriden çok uzaklaştığında (%25 sapma) güncellenir.
      if (_cachedMinY == null || _cachedMaxY == null) {
        _cachedMinY = targetMinY;
        _cachedMaxY = targetMaxY;
      } else {
        if (dataMin < _cachedMinY! || dataMin > _cachedMinY! + (span * 0.3)) {
          _cachedMinY = targetMinY;
        }
        if (dataMax > _cachedMaxY! || dataMax < _cachedMaxY! - (span * 0.3)) {
          _cachedMaxY = targetMaxY;
        }
      }

      minY = _cachedMinY!;
      maxY = _cachedMaxY!;
      if (maxY <= minY) maxY = minY + 10;
      // Negatif olamayan büyüklüklerde eksen sıfırın altına inmez
      if (dataMin >= 0 && minY < 0) minY = 0;
      // Eksen uçları yuvarlak adımlara oturtulur (0, 0.5, 1.0, ...)
      axisStep = ChartUtils.niceStep(maxY - minY);
      minY = (minY / axisStep).floorToDouble() * axisStep;
      maxY = (maxY / axisStep).ceilToDouble() * axisStep;

      if (dualAxis) {
        final ticks = ((maxY - minY) / axisStep).round();
        final ax = ChartUtils.secondaryAxis(y2Min, y2Max, ticks);
        y2AxisMin = ax.min;
        y2Step = ax.step;
        y2AxisMax = ax.min + ticks * ax.step;
      }
    }
    // Sağ eksen değerini sol eksen ölçeğine (ve geri) çevirir
    double toLeft(double v) => minY + (v - y2AxisMin) / (y2AxisMax - y2AxisMin) * (maxY - minY);
    double toRight(double v) => y2AxisMin + (v - minY) / (maxY - minY) * (y2AxisMax - y2AxisMin);

    // X Ekseni Sınırları
    double minX = 0;
    double maxX = 1;
    double xInterval = 1;

    if (isTimeX) {
      minX = _currentNow.subtract(_windowDuration).millisecondsSinceEpoch.toDouble();
      maxX = _currentNow.millisecondsSinceEpoch.toDouble();
      switch (widget.config.timeWindow) {
        case '15dk':
          xInterval = 3 * 60 * 1000.0; // 3 dk
          break;
        case '6sa':
          xInterval = 60 * 60 * 1000.0; // 1 saat
          break;
        case '24sa':
          xInterval = 4 * 3600 * 1000.0; // 4 saat
          break;
        case '1sa':
        default:
          xInterval = 10 * 60 * 1000.0; // 10 dk
          break;
      }
    } else {
      minX = xRaw.isNotEmpty ? xRaw.reduce((a, b) => a < b ? a : b) : 0;
      maxX = xRaw.isNotEmpty ? xRaw.reduce((a, b) => a > b ? a : b) : 1;
      if (minX == maxX) {
        minX -= 1;
        maxX += 1;
      }
      final dataMinX = minX;
      final margin = (maxX - minX) * 0.05;
      minX -= margin;
      maxX += margin;
      if (dataMinX >= 0 && minX < 0) minX = 0;
      // Y ekseni gibi X uçları da yuvarlak adımlara oturtulur
      xInterval = ChartUtils.niceStep(maxX - minX);
      minX = (minX / xInterval).floorToDouble() * xInterval;
      maxX = (maxX / xInterval).ceilToDouble() * xInterval;
    }

    // Spotlar ve Kesinti (Gap) Tespiti
    final List<FlSpot> y1Spots = [];
    final List<FlSpot> y2Spots = [];
    FlSpot? lastY1Spot, lastY2Spot;
    DateTime? prevTime;

    for (int i = 0; i < dataList.length; i++) {
      final d = dataList[i];
      final double? rawY1 = ChartUtils.getValue(d, widget.config.y1Parameter);
      final double? y1Val = rawY1 != null && widget.config.isNormalized
          ? ChartUtils.normalizeValue(rawY1, y1Min, y1Max)
          : rawY1;

      double? y2Val;
      if (hasY2) {
        final double? rawY2 = ChartUtils.getValue(d, widget.config.y2Parameter!);
        y2Val = rawY2 == null
            ? null
            : widget.config.isNormalized
            ? ChartUtils.normalizeValue(rawY2, y2Min, y2Max)
            : (dualAxis ? toLeft(rawY2) : rawY2);
      }

      if (isTimeX) {
        // Beklenen aralığın 2.5 katından uzun bir süre veri gelmediyse çizgiyi kes
        if (prevTime != null && SolarSeriesBuffer.isGap(prevTime, d.time)) {
          ChartUtils.addSpot(y1Spots, null, null, breakLine: true);
          if (hasY2) ChartUtils.addSpot(y2Spots, null, null, breakLine: true);
        }

        final double xVal = d.time.millisecondsSinceEpoch.toDouble();
        ChartUtils.addSpot(y1Spots, xVal, y1Val, breakLine: true);
        if (hasY2) ChartUtils.addSpot(y2Spots, xVal, y2Val, breakLine: true);
        prevTime = d.time;
      } else {
        final double? xVal = ChartUtils.getValue(d, widget.config.xParameter);
        if (xVal == null) continue;
        if (y1Val != null) {
          lastY1Spot = FlSpot(xVal, y1Val);
          y1Spots.add(lastY1Spot);
        }
        if (hasY2 && y2Val != null) {
          lastY2Spot = FlSpot(xVal, y2Val);
          y2Spots.add(lastY2Spot);
        }
      }
    }

    if (!isTimeX) {
      y1Spots.sort((a, b) => a.x.compareTo(b.x));
      if (hasY2) y2Spots.sort((a, b) => a.x.compareTo(b.x));
    }

    final double yInterval = axisStep;

    // Son ölçüm noktası vurgulanır
    final double? lastX = isTimeX && dataList.isNotEmpty
        ? dataList.last.time.millisecondsSinceEpoch.toDouble()
        : null;
    FlDotData lastDot(Color color) => FlDotData(
          show: lastX != null,
          checkToShowDot: (spot, bar) => spot.x == lastX,
          getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
            radius: 4.5,
            color: color,
            strokeWidth: 4,
            strokeColor: color.withValues(alpha: 0.25),
          ),
        );
    // X zaman değilse (ör. Işınım-Güç) noktaları X'e göre çizgiyle birleştirmek
    // anlamsız zikzaklar üretir; ilişki grafiği nokta bulutu olarak çizilir.
    final bool scatter = !isTimeX;
    FlDotData scatterDots(Color color, FlSpot? latest) => FlDotData(
          show: true,
          getDotPainter: (spot, percent, bar, index) {
            final bool isLatest = latest != null && spot.x == latest.x && spot.y == latest.y;
            return isLatest
                ? FlDotCirclePainter(
                    radius: 5,
                    color: color,
                    strokeWidth: 4,
                    strokeColor: color.withValues(alpha: 0.25),
                  )
                : FlDotCirclePainter(radius: 3, color: color.withValues(alpha: 0.45), strokeWidth: 0);
          },
        );
    BarAreaData area(Color color) => BarAreaData(
          show: true,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.0)],
          ),
        );

    return LineChartData(
      lineTouchData: LineTouchData(
        handleBuiltInTouches: true,
        touchCallback: (FlTouchEvent event, LineTouchResponse? response) {
          // Parmak ekrandayken eksen durur; kalkınca (bir noktanın üstünde olsa bile) kaymaya devam eder
          _isInteracting = isTouchHolding(event);
        },
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (spot) => isDark ? const Color(0xFF2C2C2C) : Colors.white,
          getTooltipItems: (touchedSpots) {
            return touchedSpots.map((spot) {
              if (!spot.x.isNaN && !spot.y.isNaN) {
                bool isY1 = spot.barIndex == 0;
                String param = isY1 ? widget.config.y1Parameter : (widget.config.y2Parameter ?? '');

                String xStr = '';
                if (isTimeX) {
                  final dt = DateTime.fromMillisecondsSinceEpoch(spot.x.round());
                  xStr = ChartUtils.formatTimeOnly(dt);
                } else {
                  xStr = ChartUtils.quantity(spot.x, widget.config.xParameter).toString();
                }

                double displayVal = (dualAxis && !isY1) ? toRight(spot.y) : spot.y;
                if (widget.config.isNormalized) {
                  final norm = (spot.y - 0.1) / 0.8;
                  displayVal = isY1 ? (norm * (y1Max - y1Min) + y1Min) : (norm * (y2Max - y2Min) + y2Min);
                }

                String tooltipText = '$xStr\n$param: ${ChartUtils.quantity(displayVal, param)}';
                if (widget.config.isNormalized) {
                  tooltipText += '\nNormalize: ${spot.y.toStringAsFixed(2)}';
                }

                return LineTooltipItem(
                  tooltipText,
                  TextStyle(
                    color: isY1 ? widget.config.y1Color : (widget.config.y2Color ?? Colors.blue),
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                );
              }
              return null;
            }).whereType<LineTooltipItem>().toList();
          },
        ),
      ),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: true,
        horizontalInterval: yInterval > 0 ? yInterval : 1,
        verticalInterval: xInterval > 0 ? xInterval : 1,
        getDrawingHorizontalLine: (v) => FlLine(color: gridColor, strokeWidth: 1),
        getDrawingVerticalLine: (v) => FlLine(color: gridColor, strokeWidth: 1),
      ),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: dualAxis,
            reservedSize: 42,
            interval: yInterval > 0 ? yInterval : 1,
            getTitlesWidget: (value, meta) {
              if (value < minY || value > maxY) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(left: 6.0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    ChartUtils.axisLabel(toRight(value),
                        step: y2Step, maxAbs: y2AxisMax, parameter: widget.config.y2Parameter!),
                    style: TextStyle(fontSize: 10, color: widget.config.y2Color ?? Colors.blue),
                  ),
                ),
              );
            },
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 42,
            interval: yInterval > 0 ? yInterval : 1,
            getTitlesWidget: (value, meta) {
              if (value < minY || value > maxY) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(right: 6.0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.config.isNormalized
                        ? value.toStringAsFixed(1)
                        : ChartUtils.axisLabel(value,
                            step: yInterval,
                            maxAbs: math.max(minY.abs(), maxY.abs()),
                            parameter: widget.config.y1Parameter),
                    style: TextStyle(fontSize: 10, color: dualAxis ? widget.config.y1Color : axisTextColor),
                  ),
                ),
              );
            },
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 32,
            interval: xInterval > 0 ? xInterval : 1,
            getTitlesWidget: (value, meta) {
              if (isTimeX) {
                // Pencere kenarları yuvarlak saat değildir; komşu etiketle çakışmasın
                if (value == meta.min || value == meta.max) return const SizedBox.shrink();
                final dt = DateTime.fromMillisecondsSinceEpoch(value.round());
                return Padding(
                  padding: const EdgeInsets.only(top: 6.0),
                  child: Text(
                    ChartUtils.formatTimeOnly(dt),
                    style: TextStyle(fontSize: 10, color: axisTextColor),
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(top: 6.0),
                child: Text(
                  ChartUtils.axisLabel(value,
                      step: xInterval,
                      maxAbs: math.max(minX.abs(), maxX.abs()),
                      parameter: widget.config.xParameter),
                  style: TextStyle(fontSize: 10, color: axisTextColor),
                ),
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
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
      lineBarsData: [
        LineChartBarData(
          spots: y1Spots,
          isCurved: isTimeX,
          curveSmoothness: 0.2,
          preventCurveOverShooting: true,
          color: scatter ? Colors.transparent : widget.config.y1Color,
          barWidth: scatter ? 0 : 2.4,
          isStrokeCapRound: true,
          dotData: scatter ? scatterDots(widget.config.y1Color, lastY1Spot) : lastDot(widget.config.y1Color),
          belowBarData: scatter ? BarAreaData(show: false) : area(widget.config.y1Color),
        ),
        if (hasY2)
          LineChartBarData(
            spots: y2Spots,
            isCurved: isTimeX,
            curveSmoothness: 0.2,
            preventCurveOverShooting: true,
            color: scatter ? Colors.transparent : widget.config.y2Color ?? Colors.blue,
            barWidth: scatter ? 0 : 2.4,
            isStrokeCapRound: true,
            dotData: scatter ? scatterDots(widget.config.y2Color ?? Colors.blue, lastY2Spot) : lastDot(widget.config.y2Color ?? Colors.blue),
            belowBarData: scatter ? BarAreaData(show: false) : area(widget.config.y2Color ?? Colors.blue),
          ),
      ],
    );
  }

  Widget _buildLegend(bool isDark) {
    return Wrap(
      spacing: 16,
      alignment: WrapAlignment.center,
      children: [
        _buildLegendItem(widget.config.y1Parameter, widget.config.y1Color, isDark),
        if (widget.config.y2Parameter != null && widget.config.y2Parameter != 'Yok')
          _buildLegendItem(widget.config.y2Parameter!, widget.config.y2Color ?? Colors.blue, isDark),
      ],
    );
  }

  Widget _buildLegendItem(String label, Color color, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
