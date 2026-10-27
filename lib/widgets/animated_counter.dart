import 'package:flutter/material.dart';

class AnimatedCounter extends StatelessWidget {
  final double value;
  final String unit;
  final TextStyle style;
  final int decimalPlaces;

  const AnimatedCounter({
    super.key,
    required this.value,
    required this.style,
    this.unit = '',
    this.decimalPlaces = 1,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutExpo,
      builder: (context, val, child) {
        return Text(
          '${val.toStringAsFixed(decimalPlaces)}$unit',
          style: style,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}
