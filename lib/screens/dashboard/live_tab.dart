import 'package:flutter/material.dart';

import '../../models/report_constants.dart';
import '../../models/solar_data.dart';
import '../../widgets/big_stat_card.dart';
import '../../widgets/energy_stat_card.dart';
import '../../widgets/fade_slide.dart';
import '../../widgets/metric_card.dart';
import '../../utils/unit_format.dart';
import '../../widgets/system_status_card.dart';

class LiveTab extends StatelessWidget {
  final SolarData data;
  final bool isOffline;
  final String? errorMessage;
  final double? latestEnerjiKwh;
  final DateTime? latestEnerjiBucket;
  final List<SolarData?> history;
  final DateTime Function()? clock;
  final double latitude;
  final double longitude;

  const LiveTab({
    super.key,
    required this.data,
    this.isOffline = false,
    this.errorMessage,
    this.latestEnerjiKwh,
    this.latestEnerjiBucket,
    this.history = const [],
    this.clock,
    this.latitude = kPanelLatitude,
    this.longitude = kPanelLongitude,
  });

  static int gridCount(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width > 900) return 3;
    if (width > 600) return 2;
    return 1;
  }

  static double gridAspectRatio(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width > 900) return 2.4;
    if (width > 600) return 2.2;
    if (width < 360) return 3.0; // Çok küçük ekranlarda daha basık kartlar
    return 2.5;
  }

  @override
  Widget build(BuildContext context) {
    const Color kPrimary = Color(0xFF00897B);

    final guc = livePowerDisplay(data.guc);

    final bool isWide = MediaQuery.of(context).size.width > 600;

    return Column(
      children: [
        SystemStatusCard(
          latestData: data,
          isOffline: isOffline,
          errorMessage: errorMessage,
          latitude: latitude,
          longitude: longitude,
        ),
        const SizedBox(height: 24),
        GridView.count(
          crossAxisCount: gridCount(context),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          childAspectRatio: gridAspectRatio(context),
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
                  Expanded(
                    child: FadeSlide(
                      delay: const Duration(milliseconds: 700),
                      child: BigStatCard(
                        label: 'ÜRETİLEN GÜÇ',
                        numericValue: guc.value,
                        unit: guc.unit,
                        icon: Icons.bolt_rounded,
                        color: kPrimary,
                        decimalPlaces: guc.decimals,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FadeSlide(
                      delay: const Duration(milliseconds: 800),
                      child: EnergyStatCard(
                        value: latestEnerjiKwh,
                        bucket: latestEnerjiBucket,
                        history: history,
                        clock: clock,
                        color: kPrimary,
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  FadeSlide(
                    delay: const Duration(milliseconds: 700),
                    child: BigStatCard(
                      label: 'ÜRETİLEN GÜÇ',
                      numericValue: guc.value,
                      unit: guc.unit,
                      icon: Icons.bolt_rounded,
                      color: kPrimary,
                      decimalPlaces: guc.decimals,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FadeSlide(
                    delay: const Duration(milliseconds: 800),
                    child: EnergyStatCard(
                      value: latestEnerjiKwh,
                      bucket: latestEnerjiBucket,
                      history: history,
                      clock: clock,
                      color: kPrimary,
                    ),
                  ),
                ],
              ),
      ],
    );
  }
}
