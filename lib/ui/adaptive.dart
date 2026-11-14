import 'package:flutter/material.dart';

/// Layout breakpoints in logical pixels (docs/07). Phones (360-599) get cards and
/// overflow menus; tablets and Windows keep dense tables and inline actions.
class Breakpoints {
  const Breakpoints._();

  static const double compact = 600;
  static const double medium = 900;
  static const double expanded = 1200;

  static bool isCompactWidth(double width) => width < compact;
}

/// True when the *available* width (not the screen) is phone-sized. Prefer the
/// LayoutBuilder-based widgets below inside panes; use this only at page level.
bool isCompact(BuildContext context) => Breakpoints.isCompactWidth(MediaQuery.sizeOf(context).width);

/// Dialog width that never exceeds the screen: replaces hard-coded `SizedBox(width: 560)`.
double dialogWidth(BuildContext context, {double max = 560}) {
  final available = MediaQuery.sizeOf(context).width - 48;
  return available < max ? available : max;
}

class AdaptiveAction {
  const AdaptiveAction({required this.label, required this.icon, required this.onPressed, this.primary = false, this.tonal = false});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;

  /// Wide layout only: render as a tonal filled button (secondary emphasis).
  final bool tonal;
}

/// Secondary-action bar. Wide: inline buttons. Narrow: the first `primary` action
/// stays visible and the rest move into a "more" menu, so header buttons never
/// overlap or overflow on a phone.
class AdaptiveActions extends StatelessWidget {
  const AdaptiveActions({super.key, required this.actions, this.breakpoint = Breakpoints.compact});

  final List<AdaptiveAction> actions;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth ? constraints.maxWidth : MediaQuery.sizeOf(context).width;
        if (width >= breakpoint) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in actions)
                a.primary
                    ? FilledButton.icon(onPressed: a.onPressed, icon: Icon(a.icon, size: 18), label: Text(a.label))
                    : a.tonal
                        ? FilledButton.tonalIcon(onPressed: a.onPressed, icon: Icon(a.icon, size: 18), label: Text(a.label))
                        : OutlinedButton.icon(onPressed: a.onPressed, icon: Icon(a.icon, size: 18), label: Text(a.label)),
            ],
          );
        }
        final primary = actions.where((a) => a.primary).toList();
        final rest = actions.where((a) => !a.primary).toList();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // No Flexible here: this Row may itself sit in an unbounded-width parent
            // (AppBar actions, a Row next to an Expanded), where flex children assert.
            for (final a in primary)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: a.onPressed,
                icon: Icon(a.icon, size: 16),
                label: Text(a.label, style: const TextStyle(fontSize: 12)),
              ),
            if (rest.isNotEmpty)
              PopupMenuButton<int>(
                tooltip: 'المزيد من الإجراءات',
                icon: const Icon(Icons.more_vert),
                onSelected: (i) => rest[i].onPressed?.call(),
                itemBuilder: (_) => [
                  for (var i = 0; i < rest.length; i++)
                    PopupMenuItem(
                      value: i,
                      enabled: rest[i].onPressed != null,
                      child: Row(children: [Icon(rest[i].icon, size: 18), const SizedBox(width: 8), Flexible(child: Text(rest[i].label))]),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// One record as a card: a title line, then label/value pairs. Used by DataGrid on
/// phones instead of a multi-column row that would truncate every cell.
class AdaptiveRecordCard extends StatelessWidget {
  const AdaptiveRecordCard({
    super.key,
    required this.title,
    required this.fields,
    this.trailing,
    this.onTap,
    this.footer,
  });

  final Widget title;
  final List<({String label, Widget value})> fields;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).hintColor);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: DefaultTextStyle.merge(style: const TextStyle(fontWeight: FontWeight.w700), child: title)),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 96, child: Text(f.label, style: muted)),
                    const SizedBox(width: 8),
                    Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: f.value)),
                  ],
                ),
              ),
            if (footer != null) Padding(padding: const EdgeInsets.only(top: 8), child: footer),
          ],
        ),
      ),
    );
  }
}

/// Width for a toolbar field/filter: the design width on wide screens, never wider
/// than the screen minus page padding on phones.
double fieldWidth(BuildContext context, double design) {
  final available = MediaQuery.sizeOf(context).width - 48;
  return available < design ? available : design;
}
