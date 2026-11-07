import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/rules.dart';
import 'theme.dart';
import 'widgets.dart';

/// Dependency-free charts: no plotting package means no extra license audit and
/// identical rendering on Windows and Android.
class BarSeriesChart extends StatelessWidget {
  const BarSeriesChart({
    super.key,
    required this.points,
    this.height = 168,
    this.money = false,
    this.currency = '',
    this.emptyMessage = 'لا توجد بيانات في هذه الفترة',
  });

  final List<({String label, int value})> points;
  final double height;
  final bool money;
  final String currency;
  final String emptyMessage;

  String _format(int value) => money ? MoneyRules.format(value, currency: currency) : '$value';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (points.isEmpty || points.every((p) => p.value == 0)) {
      return SizedBox(height: height, child: EmptyState(message: emptyMessage, icon: Icons.bar_chart_outlined));
    }
    final peak = points.fold<int>(1, (m, p) => math.max(m, p.value));
    return SizedBox(
      height: height,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final point in points)
              Expanded(
                child: Tooltip(
                  message: '${point.label}: ${_format(point.value)}',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: math.max(0.02, point.value / peak),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: point.value == peak ? t.primary : t.primary.withValues(alpha: 0.55),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 16,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              point.label,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: t.inkMuted, fontSize: 10),
                            ),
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
    );
  }
}

/// Horizontal proportion bar used for production and collection breakdowns.
class ShareBar extends StatelessWidget {
  const ShareBar({super.key, required this.label, required this.value, required this.peak, this.trailing});

  final String label;
  final int value;
  final int peak;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ratio = peak <= 0 ? 0.0 : (value / peak).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)),
              ?trailing,
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 7,
              backgroundColor: t.canvas,
              valueColor: AlwaysStoppedAnimation<Color>(t.primary),
            ),
          ),
        ],
      ),
    );
  }
}