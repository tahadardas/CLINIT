import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/rules.dart';
import 'adaptive.dart';
import 'theme.dart';

/// Keeps MRN, phone numbers and amounts reading left-to-right inside RTL text.
String ltrIsolate(String value) => '\u2068$value\u2069';

class LtrText extends StatelessWidget {
  const LtrText(this.data, {super.key, this.style, this.selectable = false, this.maxLines});
  final String data;
  final TextStyle? style;
  final bool selectable;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final text = selectable
        ? SelectableText(data, style: style, maxLines: maxLines, textDirection: TextDirection.ltr)
        : Text(data, style: style, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis, textDirection: TextDirection.ltr);
    return Directionality(textDirection: TextDirection.ltr, child: text);
  }
}

class MoneyText extends StatelessWidget {
  const MoneyText(this.minor, {super.key, this.currency = '', this.style, this.emphasize = false});
  final int minor;
  final String currency;
  final TextStyle? style;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = style ?? Theme.of(context).textTheme.bodyMedium!;
    return LtrText(
      MoneyRules.format(minor, currency: currency),
      style: base.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
        fontWeight: emphasize ? FontWeight.w700 : base.fontWeight,
        color: emphasize ? (minor < 0 ? t.error : t.ink) : base.color,
      ),
    );
  }
}

enum StatusTone { neutral, success, warning, error, info, pending }

/// Status is never carried by colour alone: every chip has an icon and a label
/// (docs/07 §8, WCAG 1.4.1).
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = StatusTone.neutral, this.icon, this.compact = false});

  factory StatusChip.commit(String commitState, {Key? key}) => StatusChip(
        commitState == 'committed' ? 'معتمد' : 'معلق',
        key: key,
        tone: commitState == 'committed' ? StatusTone.success : StatusTone.pending,
        icon: commitState == 'committed' ? Icons.verified_outlined : Icons.hourglass_top,
        compact: true,
      );

  final String label;
  final StatusTone tone;
  final IconData? icon;
  final bool compact;

  ({Color background, Color foreground, IconData icon}) _palette(ClinicTokens t) => switch (tone) {
        StatusTone.success => (background: t.successSoft, foreground: t.success, icon: Icons.check_circle_outline),
        StatusTone.warning => (background: t.warningSoft, foreground: t.warning, icon: Icons.warning_amber_rounded),
        StatusTone.error => (background: t.errorSoft, foreground: t.error, icon: Icons.error_outline),
        StatusTone.info => (background: t.infoSoft, foreground: t.info, icon: Icons.info_outline),
        StatusTone.pending => (background: t.warningSoft, foreground: t.warning, icon: Icons.schedule),
        StatusTone.neutral => (background: t.canvas, foreground: t.inkMuted, icon: Icons.circle_outlined),
      };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = _palette(t);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.foreground.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon ?? p.icon, size: compact ? 13 : 15, color: p.foreground),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: (compact ? Theme.of(context).textTheme.labelSmall : Theme.of(context).textTheme.labelMedium)
                  ?.copyWith(color: p.foreground, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.message, this.icon = Icons.inbox_outlined, this.action});
  final String message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 44, color: t.inkMuted.withValues(alpha: 0.55)),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: t.inkMuted)),
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry, this.title = 'تعذر إتمام العملية'});
  final String message;
  final String title;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.error_outline, color: t.error),
                  const SizedBox(width: 8),
                  Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                ]),
                const SizedBox(height: 12),
                SelectableText(message, style: Theme.of(context).textTheme.bodyMedium),
                if (onRetry != null) ...[
                  const SizedBox(height: 18),
                  OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Guards a data read. DAO calls throw on permission denial or a locked database,
/// so a screen renders a retryable error instead of taking down the whole route.
class ErrorBoundary<T> extends StatefulWidget {
  const ErrorBoundary({super.key, required this.load, required this.builder, this.initialData});
  final FutureOr<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;
  final T? initialData;

  @override
  State<ErrorBoundary<T>> createState() => _ErrorBoundaryState<T>();
}

class _ErrorBoundaryState<T> extends State<ErrorBoundary<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _data = widget.initialData;
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final value = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = value;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return ErrorView(message: describeError(_error!), onRetry: _run);
    }
    final data = _data;
    if (data == null) {
      return _loading
          ? const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          : EmptyState(message: 'لا توجد بيانات لعرضها', action: TextButton(onPressed: _run, child: const Text('تحديث')));
    }
    return widget.builder(context, data);
  }
}

/// Turns a thrown domain error into an operator-readable sentence without leaking
/// SQL, keys or patient content into the UI.
String describeError(Object error) {
  if (error is StateError) return error.message;
  if (error is ArgumentError) return error.message?.toString() ?? 'مدخلات غير صالحة';
  if (error is FormatException) return error.message;
  if (error is TimeoutException) return 'انتهت المهلة قبل إتمام العملية';
  return 'حدث خطأ غير متوقع؛ راجع سجل التدقيق أو أعد المحاولة';
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.child, this.subtitle, this.actions, this.padding = const EdgeInsets.all(18)});
  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget>? actions;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Theme.of(context).textTheme.titleMedium),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(subtitle!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted)),
                      ],
                    ],
                  ),
                ),
                if (actions != null) ...[
                  const SizedBox(width: 12),
                  Flexible(child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 4, children: actions!)),
                ],
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class FormSection extends StatelessWidget {
  const FormSection({super.key, required this.title, required this.children, this.columns = 2, this.subtitle});
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: title,
      subtitle: subtitle,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final effective = constraints.maxWidth < 560 ? 1 : columns;
          if (effective == 1) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 14), child: c)],
            );
          }
          final rows = <Widget>[];
          for (var i = 0; i < children.length; i += effective) {
            final slice = children.skip(i).take(effective).toList();
            rows.add(Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var j = 0; j < effective; j++) ...[
                    if (j > 0) const SizedBox(width: 14),
                    Expanded(child: j < slice.length ? slice[j] : const SizedBox.shrink()),
                  ],
                ],
              ),
            ));
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
        },
      ),
    );
  }
}

enum FieldKind { text, phone, number, money, multiline, date, password, email }

class SmartTextField extends StatelessWidget {
  const SmartTextField({
    super.key,
    required this.label,
    required this.controller,
    this.kind = FieldKind.text,
    this.required = false,
    this.enabled = true,
    this.helper,
    this.error,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.suffix,
    this.maxLines,
    this.focusNode,
    this.autofillHints,
    this.obscureText,
  });

  final String label;
  final TextEditingController controller;
  final FieldKind kind;
  final bool required;
  final bool enabled;
  final String? helper;
  final String? error;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final int? maxLines;
  final FocusNode? focusNode;
  final Iterable<String>? autofillHints;

  /// Overrides the password default so a reveal toggle can show the value.
  final bool? obscureText;

  bool get _ltr => kind == FieldKind.phone || kind == FieldKind.number || kind == FieldKind.money || kind == FieldKind.email || kind == FieldKind.date;

  TextInputType get _keyboard => switch (kind) {
        FieldKind.phone => TextInputType.phone,
        FieldKind.number => const TextInputType.numberWithOptions(decimal: false, signed: false),
        FieldKind.money => const TextInputType.numberWithOptions(decimal: true, signed: false),
        FieldKind.email => TextInputType.emailAddress,
        FieldKind.multiline => TextInputType.multiline,
        _ => TextInputType.text,
      };

  @override
  Widget build(BuildContext context) {
    final lines = maxLines ?? (kind == FieldKind.multiline ? 4 : 1);
    final hidden = obscureText ?? kind == FieldKind.password;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          obscureText: hidden,
          keyboardType: _keyboard,
          maxLines: hidden ? 1 : lines,
          minLines: (kind == FieldKind.multiline ? 3 : 1).clamp(1, hidden ? 1 : lines),
          textDirection: _ltr ? TextDirection.ltr : TextDirection.rtl,
          textAlign: _ltr ? TextAlign.left : TextAlign.start,
          autofillHints: autofillHints,
          inputFormatters: [
            if (kind == FieldKind.number) FilteringTextInputFormatter.digitsOnly,
            if (kind == FieldKind.phone) FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-() ]')),
            if (kind == FieldKind.money) FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]')),
            // Arabic-Indic digits are never accepted in storage (docs/07 §1).
            LengthLimitingTextInputFormatter(kind == FieldKind.multiline ? 8000 : 200),
          ],
          onChanged: (value) {
            final western = _toWesternDigits(value);
            if (western != value) {
              controller.value = TextEditingValue(
                text: western,
                selection: TextSelection.collapsed(offset: western.length),
              );
            }
            onChanged?.call(western);
          },
          onSubmitted: onSubmitted,
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            hintText: hint,
            helperText: helper,
            helperMaxLines: 2,
            errorText: error,
            errorMaxLines: 2,
            suffixIcon: suffix,
            alignLabelWithHint: kind == FieldKind.multiline,
          ),
        ),
      ],
    );
  }
}

String _toWesternDigits(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final out = StringBuffer();
  for (final rune in input.runes) {
    final c = String.fromCharCode(rune);
    final a = arabic.indexOf(c);
    final p = persian.indexOf(c);
    out.write(a >= 0 ? '$a' : (p >= 0 ? '$p' : c));
  }
  return out.toString();
}

class SmartSelect<T> extends StatelessWidget {
  const SmartSelect({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.required = false,
    this.enabled = true,
    this.helper,
    this.error,
    this.emptyLabel = 'لا توجد خيارات',
  });

  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final bool required;
  final bool enabled;
  final String? helper;
  final String? error;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return SmartTextField(
        label: label,
        controller: TextEditingController(text: emptyLabel),
        enabled: false,
        helper: helper,
      );
    }
    return DropdownButtonFormField<T>(
      initialValue: items.any((i) => i.value == value) ? value : null,
      items: items,
      onChanged: enabled ? onChanged : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        helperText: helper,
        helperMaxLines: 2,
        errorText: error,
        errorMaxLines: 2,
      ),
    );
  }
}

class GridColumn<T> {
  const GridColumn({required this.label, required this.cell, this.flex = 1, this.sortValue, this.tooltip});
  final String label;
  final Widget Function(BuildContext context, T row) cell;
  final int flex;
  final Comparable<Object>? Function(T row)? sortValue;
  final String Function(T row)? tooltip;
}

/// Dense, paginated, sortable table. Rows are built lazily so a large result set
/// never materialises every cell at once (docs/07 §7).
class DataGrid<T> extends StatefulWidget {
  const DataGrid({
    super.key,
    required this.columns,
    required this.rows,
    this.pageSize = 25,
    this.onRowTap,
    this.emptyMessage = 'لا توجد سجلات',
    this.rowHeight = 48,
    this.footer,
  });

  final List<GridColumn<T>> columns;
  final List<T> rows;
  final int pageSize;
  final void Function(T row)? onRowTap;
  final String emptyMessage;
  final double rowHeight;
  final Widget? footer;

  @override
  State<DataGrid<T>> createState() => _DataGridState<T>();
}

class _DataGridState<T> extends State<DataGrid<T>> {
  int _page = 0;
  int _sortColumn = -1;
  bool _ascending = true;

  List<T> get _ordered {
    if (_sortColumn < 0) return widget.rows;
    final selector = widget.columns[_sortColumn].sortValue;
    if (selector == null) return widget.rows;
    final copy = [...widget.rows];
    copy.sort((a, b) {
      final av = selector(a);
      final bv = selector(b);
      if (av == null && bv == null) return 0;
      if (av == null) return 1;
      if (bv == null) return -1;
      return _ascending ? av.compareTo(bv) : bv.compareTo(av);
    });
    return copy;
  }

  @override
  void didUpdateWidget(DataGrid<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pages = _pageCount(widget.rows.length);
    if (_page >= pages) _page = pages == 0 ? 0 : pages - 1;
  }

  int _pageCount(int total) => total == 0 ? 0 : (total / widget.pageSize).ceil();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final rows = _ordered;
    if (rows.isEmpty) {
      return Card(child: SizedBox(height: 220, child: EmptyState(message: widget.emptyMessage)));
    }
    final pages = _pageCount(rows.length);
    final page = _page.clamp(0, pages - 1);
    final slice = rows.skip(page * widget.pageSize).take(widget.pageSize).toList();
    final headerStyle = Theme.of(context).textTheme.labelMedium?.copyWith(color: t.inkMuted, fontWeight: FontWeight.w700);

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.hasBoundedWidth && Breakpoints.isCompactWidth(constraints.maxWidth);
      return compact ? _buildCards(context, rows, slice, pages, page) : _buildTable(context, rows, slice, pages, page, headerStyle);
    });
  }

  /// Phone layout: one card per record (first column is the title, the others
  /// become label/value pairs; a column with an empty label is treated as actions).
  Widget _buildCards(BuildContext context, List<T> rows, List<T> slice, int pages, int page) {
    final cols = widget.columns;
    final actionIndex = cols.indexWhere((c) => c.label.trim().isEmpty);
    final dataCols = [
      for (var i = 1; i < cols.length; i++)
        if (i != actionIndex) cols[i],
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: slice.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final row = slice[index];
              return AdaptiveRecordCard(
                title: cols.first.cell(context, row),
                fields: [for (final c in dataCols) (label: c.label, value: c.cell(context, row))],
                footer: actionIndex > 0 ? Align(alignment: AlignmentDirectional.centerEnd, child: cols[actionIndex].cell(context, row)) : null,
                onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(row),
              );
            },
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text('${rows.length} سجل', style: Theme.of(context).textTheme.labelSmall),
                if (pages > 1) ...[
                  IconButton(
                    tooltip: 'الصفحة السابقة',
                    onPressed: page == 0 ? null : () => setState(() => _page = page - 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  Text('${page + 1} / $pages', style: Theme.of(context).textTheme.labelSmall),
                  IconButton(
                    tooltip: 'الصفحة التالية',
                    onPressed: page >= pages - 1 ? null : () => setState(() => _page = page + 1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                ],
                if (widget.footer != null) widget.footer!,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(BuildContext context, List<T> rows, List<T> slice, int pages, int page, TextStyle? headerStyle) {
    final t = context.tokens;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: t.canvas,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                for (var i = 0; i < widget.columns.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    flex: widget.columns[i].flex,
                    child: InkWell(
                      onTap: widget.columns[i].sortValue == null
                          ? null
                          : () => setState(() {
                                if (_sortColumn == i) {
                                  _ascending = !_ascending;
                                } else {
                                  _sortColumn = i;
                                  _ascending = true;
                                }
                              }),
                      child: Row(
                        children: [
                          Flexible(child: Text(widget.columns[i].label, style: headerStyle, overflow: TextOverflow.ellipsis)),
                          if (_sortColumn == i) ...[
                            const SizedBox(width: 4),
                            Icon(_ascending ? Icons.arrow_upward : Icons.arrow_downward, size: 13, color: t.primary),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: slice.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final row = slice[index];
              final tooltip = widget.columns.first.tooltip?.call(row);
              final cellRow = InkWell(
                onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(row),
                child: Container(
                  constraints: BoxConstraints(minHeight: widget.rowHeight),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  color: index.isOdd ? t.canvas.withValues(alpha: 0.45) : t.card,
                  child: Row(
                    children: [
                      for (var i = 0; i < widget.columns.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(flex: widget.columns[i].flex, child: widget.columns[i].cell(context, row)),
                      ],
                    ],
                  ),
                ),
              );
              return tooltip == null || tooltip.isEmpty ? cellRow : Tooltip(message: tooltip, child: cellRow);
            },
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Text('${rows.length} سجل', style: Theme.of(context).textTheme.labelSmall),
                if (widget.footer != null) ...[const SizedBox(width: 16), Expanded(child: widget.footer!)],
                const Spacer(),
                if (pages > 1) ...[
                  IconButton(
                    tooltip: 'الصفحة السابقة',
                    onPressed: page == 0 ? null : () => setState(() => _page = page - 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  Text('صفحة ${page + 1} من $pages', style: Theme.of(context).textTheme.labelSmall),
                  IconButton(
                    tooltip: 'الصفحة التالية',
                    onPressed: page >= pages - 1 ? null : () => setState(() => _page = page + 1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const [], this.leading});
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 720;
          final heading = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.headlineSmall),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(subtitle!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted)),
                    ],
                  ],
                ),
              ),
            ],
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, if (actions.isNotEmpty) ...[const SizedBox(height: 12), Wrap(spacing: 8, runSpacing: 8, children: actions)]],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: heading),
              if (actions.isNotEmpty) ...[const SizedBox(width: 16), Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: actions)],
            ],
          );
        },
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, this.icon, this.tone = StatusTone.neutral, this.caption, this.onTap});
  final String label;
  final Widget value;
  final IconData? icon;
  final StatusTone tone;
  final String? caption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final accent = switch (tone) {
      StatusTone.success => t.success,
      StatusTone.warning => t.warning,
      StatusTone.error => t.error,
      StatusTone.info => t.info,
      StatusTone.pending => t.warning,
      StatusTone.neutral => t.primary,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: accent, size: 22),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: t.inkMuted)),
                    const SizedBox(height: 6),
                    DefaultTextStyle.merge(style: Theme.of(context).textTheme.headlineSmall!, child: value),
                    if (caption != null) ...[
                      const SizedBox(height: 4),
                      Text(caption!, style: Theme.of(context).textTheme.labelSmall),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum SaveState { idle, saving, saved, error }

class SaveIndicator extends StatelessWidget {
  const SaveIndicator({super.key, required this.state, this.message});
  final SaveState state;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (label, color, icon) = switch (state) {
      SaveState.idle => ('لم يتم الحفظ بعد', t.inkMuted, Icons.edit_note),
      SaveState.saving => ('جارٍ الحفظ...', t.info, Icons.sync),
      SaveState.saved => (message ?? 'تم الحفظ', t.success, Icons.check_circle_outline),
      SaveState.error => (message ?? 'فشل الحفظ', t.error, Icons.error_outline),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (state == SaveState.saving)
          SizedBox(width: fieldWidth(context, 15), height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: color))
        else
          Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
      ],
    );
  }
}

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'تأكيد',
  bool destructive = false,
}) async {
  final t = context.tokens;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(children: [
        Icon(destructive ? Icons.warning_amber_rounded : Icons.help_outline, color: destructive ? t.error : t.primary),
        const SizedBox(width: 8),
        Expanded(child: Text(title)),
      ]),
      content: SizedBox(width: dialogWidth(context, max: 460), child: Text(message)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: t.error, foregroundColor: Colors.white) : null,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Destructive and clinical actions require a written reason; it goes to the audit chain.
Future<String?> askReason(
  BuildContext context, {
  required String title,
  required String label,
  String message = '',
  String confirmLabel = 'تأكيد',
  bool destructive = false,
  int minLength = 3,
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _ReasonDialog(
      title: title,
      label: label,
      message: message,
      confirmLabel: confirmLabel,
      destructive: destructive,
      minLength: minLength,
    ),
  );
}

class ClinicalCorrection {
  const ClinicalCorrection({required this.reason, required this.notes, required this.diagnosis});
  final String reason;
  final String notes;
  final String diagnosis;
}

Future<ClinicalCorrection?> askClinicalCorrection(
  BuildContext context, {
  required String initialNotes,
  required String initialDiagnosis,
}) {
  return showDialog<ClinicalCorrection>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ClinicalCorrectionDialog(initialNotes: initialNotes, initialDiagnosis: initialDiagnosis),
  );
}

class _ClinicalCorrectionDialog extends StatefulWidget {
  const _ClinicalCorrectionDialog({required this.initialNotes, required this.initialDiagnosis});
  final String initialNotes;
  final String initialDiagnosis;

  @override
  State<_ClinicalCorrectionDialog> createState() => _ClinicalCorrectionDialogState();
}

class _ClinicalCorrectionDialogState extends State<_ClinicalCorrectionDialog> {
  late final TextEditingController _reason;
  late final TextEditingController _notes;
  late final TextEditingController _diagnosis;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reason = TextEditingController();
    _notes = TextEditingController(text: widget.initialNotes);
    _diagnosis = TextEditingController(text: widget.initialDiagnosis);
  }

  @override
  void dispose() {
    _reason.dispose();
    _notes.dispose();
    _diagnosis.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _reason.text.trim();
    final notes = _notes.text.trim();
    final diagnosis = _diagnosis.text.trim();
    if (reason.length < 5) {
      setState(() => _error = 'اكتب سبباً واضحاً للتصحيح (5 أحرف على الأقل)');
      return;
    }
    if (notes.isEmpty && diagnosis.isEmpty) {
      setState(() => _error = 'يجب إبقاء ملاحظة أو تشخيص واحد على الأقل');
      return;
    }
    if (notes == widget.initialNotes && diagnosis == widget.initialDiagnosis) {
      setState(() => _error = 'لم يتغير محتوى الزيارة؛ عدّل الملاحظات أو التشخيص');
      return;
    }
    Navigator.pop(context, ClinicalCorrection(reason: reason, notes: notes, diagnosis: diagnosis));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تصحيح زيارة موقعة'),
      content: SizedBox(
        width: dialogWidth(context, max: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('يبقى المحتوى الأصلي محفوظاً، ويُضاف هذا التصحيح مؤرخاً إلى سجل الزيارة.'),
              const SizedBox(height: 12),
              TextField(controller: _reason, autofocus: true, decoration: const InputDecoration(labelText: 'سبب التصحيح *')),
              const SizedBox(height: 10),
              TextField(controller: _notes, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'الملاحظات المصححة')),
              const SizedBox(height: 10),
              TextField(controller: _diagnosis, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'التشخيص المصحح')),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _submit, child: const Text('حفظ التصحيح')),
      ],
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  final String title;
  final String label;
  final String message;
  final String confirmLabel;
  final bool destructive;
  final int minLength;

  const _ReasonDialog({
    required this.title,
    required this.label,
    required this.message,
    required this.confirmLabel,
    required this.destructive,
    required this.minLength,
  });

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: dialogWidth(context, max: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.message.isNotEmpty) ...[Text(widget.message), const SizedBox(height: 14)],
            SmartTextField(
              label: widget.label,
              controller: _controller,
              kind: FieldKind.multiline,
              required: true,
              error: _error,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          style: widget.destructive
              ? FilledButton.styleFrom(backgroundColor: t.error, foregroundColor: Colors.white)
              : null,
          onPressed: () {
            if (_controller.text.trim().length < widget.minLength) {
              setState(() => _error = 'السبب مطلوب (${widget.minLength} أحرف على الأقل)');
              return;
            }
            Navigator.pop(context, _controller.text.trim());
          },
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  final t = context.tokens;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(children: [
        Icon(error ? Icons.error_outline : Icons.check_circle_outline, color: error ? t.error : t.success, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(message, style: TextStyle(color: t.sidebarInk))),
      ]),
      backgroundColor: error ? t.errorSoft : t.sidebar,
      duration: Duration(seconds: error ? 6 : 3),
    ));
}
