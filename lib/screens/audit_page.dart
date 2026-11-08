import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../ui/widgets.dart';

class AuditPage extends StatefulWidget {
  const AuditPage({super.key});

  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final events = store.auditEvents(search: _search.text.trim(), limit: 300);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SectionCard(
          title: 'سجل التدقيق',
          subtitle: '${events.length} حدث — سلسلة تجزئة غير قابلة للتعديل',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmartTextField(
                label: 'بحث في السجل',
                controller: _search,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              if (events.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('لا توجد أحداث مطابقة')),
                )
              else
                DataGrid<AuditEvent>(
                  columns: [
                    GridColumn(label: 'الوقت', cell: (_, e) => Text(DateFmt.dateTime(e.createdAt))),
                    GridColumn(label: 'المستخدم', cell: (_, e) => Text(e.actorName)),
                    GridColumn(label: 'الحدث', cell: (_, e) => Text(e.event, style: const TextStyle(fontWeight: FontWeight.w600))),
                    GridColumn(label: 'الهدف', cell: (_, e) => Text(e.targetId.length > 12 ? '${e.targetId.substring(0, 12)}…' : e.targetId)),
                    GridColumn(label: 'التفاصيل', flex: 2, cell: (_, e) => Text(e.details, maxLines: 2, overflow: TextOverflow.ellipsis)),
                  ],
                  rows: events,
                  pageSize: 30,
                ),
            ],
          ),
        ),
      ],
    );
  }
}