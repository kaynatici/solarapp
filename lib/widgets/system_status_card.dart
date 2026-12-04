import 'dart:async';
import 'package:flutter/material.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';

class SystemStatusCard extends StatefulWidget {
  final SolarData? latestData;
  final bool isOffline;
  final String? errorMessage;
  final double latitude;
  final double longitude;

  const SystemStatusCard({
    super.key,
    required this.latestData,
    required this.isOffline,
    required this.errorMessage,
    this.latitude = kPanelLatitude,
    this.longitude = kPanelLongitude,
  });

  @override
  State<SystemStatusCard> createState() => _SystemStatusCardState();
}

class _SystemStatusCardState extends State<SystemStatusCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Gecikme süresini (saniye) gerçek zamanlı akıtmak için Timer kullanıyoruz
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

    if (widget.latestData == null) return const SizedBox.shrink();
    
    final DateTime now = DateTime.now();
    final bool night = isNightMode(widget.latestData, now,
        latitude: widget.latitude, longitude: widget.longitude);
    final bool stale = isDataStale(widget.latestData, now,
        latitude: widget.latitude, longitude: widget.longitude);

    // Firebase durumu
    String firebaseValue = 'Aktif';
    Color? firebaseColor;
    if (widget.errorMessage != null) {
      firebaseValue = 'Bağlantı Hatası';
      firebaseColor = Colors.red;
    } else if (widget.isOffline) {
      firebaseValue = 'Bağlantı Yok';
      firebaseColor = Colors.red;
    } else if (night) {
      firebaseValue = 'Gece Modu';
      firebaseColor = const Color(0xFF5C6BC0);
    } else if (stale) {
      firebaseValue = 'Veri Bekleniyor';
      firebaseColor = Colors.orange;
    }

    // Veri Akışı Durumu (Sensör)
    String dataFlowValue = 'Aktif';
    bool dataFlowOk = true;
    Color? dataFlowColor;
    if (night) {
      dataFlowValue = 'Üretim Yok';
      dataFlowOk = true;
      dataFlowColor = const Color(0xFF5C6BC0);
    } else if (stale) {
      dataFlowValue = 'Durdu';
      dataFlowOk = false;
      dataFlowColor = Colors.red;
    } else {
      dataFlowValue = 'Aktif';
      dataFlowOk = true;
      dataFlowColor = null;
    }
    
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
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF004D40) : const Color(0xFFE0F2F1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.monitor_heart_outlined, color: kPrimary, size: 22),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Sistem Durumu',
                  style: TextStyle(
                    color: kTextDark,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildStatusItem(
                icon: Icons.wifi,
                title: 'İnternet',
                value: widget.isOffline ? 'Bağlı Değil' : 'Bağlı',
                isOk: !widget.isOffline,
              ),
              _buildStatusItem(
                icon: Icons.cloud_sync,
                title: 'Firebase',
                value: firebaseValue,
                isOk: (firebaseValue == 'Aktif' || firebaseValue == 'Gece Modu'),
                colorOverride: firebaseColor,
              ),
              _buildStatusItem(
                icon: night ? Icons.nightlight_round : Icons.sensors,
                title: night ? 'Üretim Durumu' : 'Veri Akışı',
                value: dataFlowValue,
                isOk: dataFlowOk,
                colorOverride: dataFlowColor,
              ),
              _buildStatusItem(
                icon: Icons.cloud_off,
                title: 'Offline Mod',
                value: widget.isOffline ? 'Açık' : 'Kapalı',
                isOk: !widget.isOffline,
                colorOverride: widget.isOffline ? Colors.orange : kPrimary,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusItem({
    required IconData icon,
    required String title,
    required String value,
    required bool isOk,
    Color? colorOverride,
  }) {
    final Color statusColor = colorOverride ?? (isOk ? const Color(0xFF00897B) : Colors.red);
    final Color bgColor = statusColor.withValues(alpha: 0.1);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: statusColor, size: 20),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor.withValues(alpha: 0.8),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
