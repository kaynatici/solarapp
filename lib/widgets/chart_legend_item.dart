import 'package:flutter/material.dart';

class ChartLegendItem extends StatelessWidget {
  final String title;
  final Color color;

  const ChartLegendItem({
    super.key,
    required this.title,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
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
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? const Color(0xFFB0B0B0) : const Color(0xFF555555),
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
