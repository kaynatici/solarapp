import 'package:flutter/material.dart';
import 'animated_counter.dart';

class MetricCard extends StatelessWidget {
  final String title;
  final double numericValue;
  final String unit;
  final Color color;
  final int decimalPlaces;

  const MetricCard({
    super.key,
    required this.title,
    required this.numericValue,
    required this.color,
    this.unit = '',
    this.decimalPlaces = 1,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: AnimatedCounter(
              value: numericValue,
              unit: unit,
              decimalPlaces: decimalPlaces,
              style: TextStyle(
                color: color,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
