import 'package:flutter/material.dart';
import '../app.dart';
import '../clinical/anatomical_skeleton.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';

/// Full Orthopedic Surgery and Musculoskeletal Specialty Page.
/// Implements REQ-MOD-002, REQ-MOD-005, interactive skeletal diagram,
/// and complete bone-level clinical dossier.
class OrthopedicsPage extends StatefulWidget {
  const OrthopedicsPage({super.key, this.patient, this.embedded = false});

  final Patient? patient;
  final bool embedded;

  @override
  State<OrthopedicsPage> createState() => _OrthopedicsPageState();
}

class _OrthopedicsPageState extends State<OrthopedicsPage> {
  String? _selectedPatientId;
  String? _selectedBoneId;
  String _selectedRegion = 'all';
  String _searchBoneQuery = '';
  int _mobileTab = 0;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final store = AppScope.of(context).store;
      final active = widget.patient ?? AppScope.of(context).activePatient;
      if (active != null) {
        _selectedPatientId = active.id;
      } else {
        final patients = store.patients();
        if (patients.isNotEmpty && _selectedPatientId == null) {
          _selectedPatientId = patients.first.id;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final patients = store.patients();
    final patient = _selectedPatientId != null ? store.patientById(_selectedPatientId!) : null;

    final boneRecords = _selectedPatientId != null
        ? store.orthopedicBones(patientId: _selectedPatientId!)
        : <OrthopedicBoneRecord>[];

    final procedures = _selectedPatientId != null
        ? store.orthopedicProcedures(patientId: _selectedPatientId!)
        : <OrthopedicProcedure>[];

    // Filter bones by search query and region
    final filteredBoneKeys = OrthopedicRules.bones.keys.where((k) {
      final b = OrthopedicRules.bones[k]!;
      if (_selectedRegion != 'all' && b.region != _selectedRegion) return false;
      if (_searchBoneQuery.trim().isEmpty) return true;
      final q = _searchBoneQuery.toLowerCase();
      return b.nameAr.toLowerCase().contains(q) ||
          b.nameEn.toLowerCase().contains(q) ||
          k.toLowerCase().contains(q);
    }).toList();

    final activeFracturesCount = boneRecords.where((b) => b.conditionType == 'fracture').length;
    final activeProcsCount = procedures.length;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F8FA),
      body: Padding(
        padding: EdgeInsets.all(widget.embedded ? 8 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Bar: Patient Selector & Specialty Header (only when not embedded)
            if (!widget.embedded) ...[
              _buildHeader(patients, patient),
              const SizedBox(height: 16),
            ],

            // Main Content Area: Skeletal View + Side Bone Explorer Panel
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 750;

                  final skeletonCard = Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Region Filter Tabs
                          _buildRegionFilterTabs(),
                          const SizedBox(height: 12),
                          // Interactive Skeleton Chart
                          Expanded(
                            child: _selectedPatientId == null
                                ? const Center(child: Text('يرجى اختيار مريض لعرض المخطط العظمي'))
                                : AnatomicalSkeletonView(
                                    boneRecords: boneRecords,
                                    procedures: procedures,
                                    selectedBoneId: _selectedBoneId,
                                    filterRegion: _selectedRegion,
                                    onBoneSelected: (boneId) {
                                      setState(() => _selectedBoneId = boneId);
                                      _openBoneDossier(boneId);
                                    },
                                  ),
                          ),
                          const SizedBox(height: 8),
                          // Color Coding Legend
                          _buildLegend(),
                        ],
                      ),
                    ),
                  );

                  final explorerCard = Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Metric Summary Cards
                          Row(
                            children: [
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'عظام مشخصة',
                                  value: '${boneRecords.length}',
                                  color: const Color(0xFF0F766E),
                                  icon: Icons.accessibility_new_rounded,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'كسور نشطة',
                                  value: '$activeFracturesCount',
                                  color: const Color(0xFFEF4444),
                                  icon: Icons.broken_image_rounded,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'إجراءات وعمليات',
                                  value: '$activeProcsCount',
                                  color: const Color(0xFFD97706),
                                  icon: Icons.healing_rounded,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Search Bone Input
                          TextField(
                            decoration: InputDecoration(
                              hintText: 'بحث في العظام (فخذ، ترقوة، femur...)...',
                              prefixIcon: const Icon(Icons.search, size: 20),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              isDense: true,
                            ),
                            onChanged: (val) => setState(() => _searchBoneQuery = val),
                          ),
                          const SizedBox(height: 12),

                          // Bones List View
                          Expanded(
                            child: filteredBoneKeys.isEmpty
                                ? const Center(child: Text('لا توجد عظام مطابقة للبحث'))
                                : ListView.separated(
                                    itemCount: filteredBoneKeys.length,
                                    separatorBuilder: (_, _) => const Divider(height: 1),
                                    itemBuilder: (context, index) {
                                      final boneId = filteredBoneKeys[index];
                                      final b = OrthopedicRules.bones[boneId]!;
                                      final record = boneRecords.cast<OrthopedicBoneRecord?>().firstWhere(
                                            (r) => r?.boneId == boneId && r?.status != 'resolved',
                                            orElse: () => null,
                                          );
                                      final isSelected = _selectedBoneId == boneId;

                                      return ListTile(
                                        dense: true,
                                        selected: isSelected,
                                        selectedTileColor: const Color(0xFF0F766E).withValues(alpha: 0.1),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        leading: CircleAvatar(
                                          radius: 14,
                                          backgroundColor: record != null
                                              ? (record.conditionType == 'fracture'
                                                  ? const Color(0xFFEF4444)
                                                  : const Color(0xFF0F766E))
                                              : const Color(0xFFE2E8F0),
                                          child: Icon(
                                            record != null ? Icons.warning_rounded : Icons.lens_rounded,
                                            size: 14,
                                            color: record != null ? Colors.white : const Color(0xFF94A3B8),
                                          ),
                                        ),
                                        title: Text(
                                          b.nameAr,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                        ),
                                        subtitle: Text(
                                          b.nameEn,
                                          style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                                        ),
                                        trailing: record != null
                                            ? Chip(
                                                label: Text(
                                                  record.conditionLabel,
                                                  style: const TextStyle(fontSize: 10, color: Colors.white),
                                                ),
                                                backgroundColor: record.conditionType == 'fracture'
                                                    ? const Color(0xFFEF4444)
                                                    : const Color(0xFF0F766E),
                                                visualDensity: VisualDensity.compact,
                                                padding: EdgeInsets.zero,
                                              )
                                            : const Icon(Icons.arrow_forward_ios_rounded, size: 12),
                                        onTap: () {
                                          setState(() => _selectedBoneId = boneId);
                                          _openBoneDossier(boneId);
                                        },
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  );

                  if (isCompact) {
                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(value: 0, icon: Icon(Icons.accessibility_new_rounded, size: 18), label: Text('المخطط الهيكلي')),
                              ButtonSegment(value: 1, icon: Icon(Icons.list_alt_rounded, size: 18), label: Text('سجل العظام والكسور')),
                            ],
                            selected: {_mobileTab},
                            onSelectionChanged: (s) => setState(() => _mobileTab = s.first),
                          ),
                        ),
                        Expanded(child: _mobileTab == 0 ? skeletonCard : explorerCard),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: skeletonCard),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: explorerCard),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(List<Patient> patients, Patient? patient) {
    final title = Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF164E63),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.accessibility_new_rounded, color: Colors.white, size: 28),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'عيادة جراحة العظام والمفاصل 🦴',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              Text(
                'المخطط العظمي التفاعلي، تشخيص الكسور، العمليات الجراحية، والزرعات والمستهلكات',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
    final selector =
Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _selectedPatientId,
              isExpanded: true,
              hint: const Text('اختر المريض...'),
              items: patients.map((p) {
                return DropdownMenuItem<String>(
                  value: p.id,
                  child: Text('${p.name} (${p.mrn})', overflow: TextOverflow.ellipsis),
                );
              }).toList(),
              onChanged: (val) {
                setState(() {
                  _selectedPatientId = val;
                  _selectedBoneId = null;
                });
                if (val != null) {
                  AppScope.read(context).setActivePatient(val);
                }
              },
            ),
          ),
        );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [title, const SizedBox(height: 12), selector]);
        }
        return Row(children: [Expanded(child: title), const SizedBox(width: 16), SizedBox(width: 280, child: selector)]);
      },
    );
  }

  Widget _buildRegionFilterTabs() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: OrthopedicRules.regions.entries.map((e) {
          final isSelected = _selectedRegion == e.key;
          return Padding(
            padding: const EdgeInsets.only(left: 6),
            child: FilterChip(
              label: Text(e.value),
              selected: isSelected,
              selectedColor: const Color(0xFF164E63),
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : const Color(0xFF1E293B),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 12,
              ),
              backgroundColor: Colors.white,
              checkmarkColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              side: BorderSide(
                color: isSelected ? const Color(0xFF164E63) : const Color(0xFFCBD5E1),
              ),
              onSelected: (_) => setState(() => _selectedRegion = e.key),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildLegend() {
    final items = [
      ('سليم وطبيعي', const Color(0xFFCBD5E1)),
      ('كسر عظمي', const Color(0xFFEF4444)),
      ('خلع مفصلي', const Color(0xFFF97316)),
      ('تنكس / فصال', const Color(0xFF8B5CF6)),
      ('رض / كدمة', const Color(0xFF3B82F6)),
      ('تشوه عظمي', const Color(0xFFEC4899)),
      ('محدد حالياً', const Color(0xFF0F766E)),
    ];

    return Wrap(
      spacing: 12,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: items.map((it) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: it.$2,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: Colors.black26),
              ),
            ),
            const SizedBox(width: 4),
            Text(it.$1, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 10, color: Colors.grey.shade700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  void _openBoneDossier(String boneId) {
    if (_selectedPatientId == null) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _BoneDossierDialog(
        patientId: _selectedPatientId!,
        boneId: boneId,
      ),
    ).then((_) => setState(() {}));
  }
}

/// Comprehensive Bone Dossier Dialog.
/// Tabs:
/// 1. Diagnosis & Clinical Exam (التشخيص والكشف العظمي)
/// 2. Procedures, Surgeries & Pricing (العمليات والتسعير)
/// 3. Implants, Consumables & Profitability (الزرعات والمستهلكات والربحية)
/// 4. Radiography & Attached Scans (الأشعة والتصوير الطبي)
class _BoneDossierDialog extends StatefulWidget {
  const _BoneDossierDialog({
    required this.patientId,
    required this.boneId,
  });

  final String patientId;
  final String boneId;

  @override
  State<_BoneDossierDialog> createState() => _BoneDossierDialogState();
}

class _BoneDossierDialogState extends State<_BoneDossierDialog> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Tab 1: Findings form
  String _conditionType = 'normal';
  String _classification = '';
  String _romDegrees = '';
  String _healingStage = 'acute';
  String _status = 'active';
  final _notesCtrl = TextEditingController();

  // Tab 2: Procedure & Pricing form
  String _procedureType = 'casting';
  final _procTitleCtrl = TextEditingController(text: 'جبيرة طبية وتثبيت');
  String _implantType = 'cast';
  final _costCtrl = TextEditingController(text: '60.00');
  final _addonCostCtrl = TextEditingController(text: '0.00');
  final _addonNameCtrl = TextEditingController();
  final _procNotesCtrl = TextEditingController();
  bool _createInvoice = true;

  // Tab 3: Consumables form
  final _matNameCtrl = TextEditingController(text: 'جبيرة Fiberglass');
  final _matQtyCtrl = TextEditingController(text: '1.0');
  final _matUnitCtrl = TextEditingController(text: 'لفة');
  final _matCostCtrl = TextEditingController(text: '15.00');

  bool _boneLoaded = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_boneLoaded) {
      _boneLoaded = true;
      final store = AppScope.of(context).store;
      final existing = store.orthopedicBoneByCode(patientId: widget.patientId, boneId: widget.boneId);
      if (existing != null) {
        _conditionType = existing.conditionType;
        _classification = existing.classification;
        _romDegrees = existing.romDegrees;
        _healingStage = existing.healingStage;
        _status = existing.status;
        _notesCtrl.text = existing.notes;
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _notesCtrl.dispose();
    _procTitleCtrl.dispose();
    _costCtrl.dispose();
    _addonCostCtrl.dispose();
    _addonNameCtrl.dispose();
    _procNotesCtrl.dispose();
    _matNameCtrl.dispose();
    _matQtyCtrl.dispose();
    _matUnitCtrl.dispose();
    _matCostCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final patient = store.patientById(widget.patientId);
    final boneName = OrthopedicRules.boneName(widget.boneId);
    final boneNameEn = OrthopedicRules.boneNameEn(widget.boneId);
    final boneRegion = OrthopedicRules.boneRegion(widget.boneId);

    final procedures = store.orthopedicProcedures(patientId: widget.patientId, boneId: widget.boneId);
    final consumables = store.orthopedicConsumables(patientId: widget.patientId, boneId: widget.boneId);
    final profit = store.calculateBoneProfitability(patientId: widget.patientId, boneId: widget.boneId);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 720),
        child: Column(
          children: [
            // Dialog Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFF164E63),
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.accessibility_new_rounded, color: Colors.white, size: 26),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ملف العظمة: $boneName ($boneNameEn)',
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'المريض: ${patient?.name ?? ""} | المنطقة: ${OrthopedicRules.regions[boneRegion] ?? boneRegion}',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12),
                      ),
                    ],
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Tab Bar
            Container(
              color: Colors.white,
              child: TabBar(
                controller: _tabController,
                labelColor: const Color(0xFF0F766E),
                unselectedLabelColor: const Color(0xFF64748B),
                indicatorColor: const Color(0xFF0F766E),
                indicatorWeight: 3,
                tabs: const [
                  Tab(icon: Icon(Icons.description_outlined), text: 'الكشف السريري 🦴'),
                  Tab(icon: Icon(Icons.healing_outlined), text: 'العمليات والتسعير ⚙️'),
                  Tab(icon: Icon(Icons.biotech_outlined), text: 'الزرعات والمستهلكات 🔩'),
                  Tab(icon: Icon(Icons.image_outlined), text: 'الأشعة والتصوير 🩻'),
                ],
              ),
            ),
            const Divider(height: 1),

            // Tab Views
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // Tab 1: Findings form
                  _buildFindingsTab(store, boneName),
                  // Tab 2: Procedures form
                  _buildProceduresTab(store, procedures),
                  // Tab 3: Consumables and profitability tab
                  _buildConsumablesTab(store, consumables, profit),
                  // Tab 4: Radiology and attachments tab
                  _buildRadiologyTab(store, patient),
                ],
              ),
            ),

            // Bottom Actions Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('إغلاق النافذة'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    onPressed: () => _saveBoneFinding(store, boneName, boneRegion),
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: const Text('حفظ كشف العظمة 💾'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- Tab 1: Findings ---
  Widget _buildFindingsTab(ClinicStore store, String boneName) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _conditionType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'التشخيص / حالة العظمة *',
                    border: OutlineInputBorder(),
                  ),
                  items: OrthopedicRules.conditions.entries.map((e) {
                    return DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _conditionType = val);
                  },
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _healingStage,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'مرحلة الالتئام والاندمال *',
                    border: OutlineInputBorder(),
                  ),
                  items: OrthopedicRules.healingStages.entries.map((e) {
                    return DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _healingStage = val);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'تصنيف الكسر / الإصابة (Gustilo, مفتت، متبدل، شعري...)',
                    border: OutlineInputBorder(),
                    hintText: 'مثال: كسر متبدل في الثلث المتوسط مع إزاحة',
                  ),
                  controller: TextEditingController(text: _classification),
                  onChanged: (val) => _classification = val,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'مجال حركة المفصل والعظم (Range of Motion - ROM)',
                    border: OutlineInputBorder(),
                    hintText: 'مثال: بسط 0° - عطف 90° مع ألم',
                  ),
                  controller: TextEditingController(text: _romDegrees),
                  onChanged: (val) => _romDegrees = val,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          DropdownButtonFormField<String>(
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'حالة الخطة السريرية للعظمة',
              border: OutlineInputBorder(),
            ),
            items: OrthopedicRules.statuses.entries.map((e) {
              return DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis));
            }).toList(),
            onChanged: (val) {
              if (val != null) setState(() => _status = val);
            },
          ),
          const SizedBox(height: 16),

          TextField(
            controller: _notesCtrl,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'ملاحظات الكشف السريري والعصبي الوعائي',
              border: OutlineInputBorder(),
              hintText: 'سجل تفاصيل الفحص السريري، التروية المحيطية، النبض، وحالة الجلد المحيط بالكسر...',
            ),
          ),
        ],
      ),
    );
  }

  void _saveBoneFinding(ClinicStore store, String boneName, String boneRegion) {
    store.saveOrthopedicBone(
      patientId: widget.patientId,
      boneId: widget.boneId,
      boneName: boneName,
      region: boneRegion,
      conditionType: _conditionType,
      classification: _classification,
      romDegrees: _romDegrees,
      healingStage: _healingStage,
      notes: _notesCtrl.text.trim(),
      status: _status,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حفظ تشخيص العظمة بنجاح ✅')),
    );
  }

  // --- Tab 2: Procedures & Pricing ---
  Widget _buildProceduresTab(ClinicStore store, List<OrthopedicProcedure> procedures) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Add Procedure Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'تسجيل عملية / إجراء علاجي على العظمة ⚙️',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _procedureType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'نوع الإجراء الطبي *',
                          border: OutlineInputBorder(),
                        ),
                        items: OrthopedicRules.procedureTypes.entries.map((e) {
                          return DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis));
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _procedureType = val;
                              _procTitleCtrl.text = OrthopedicRules.procedureTypes[val] ?? '';
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _implantType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'وسيلة التثبيت / الزرعة *',
                          border: OutlineInputBorder(),
                        ),
                        items: OrthopedicRules.implantTypes.entries.map((e) {
                          return DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis));
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _implantType = val);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _procTitleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'عنوان الإجراء *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _costCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'السعر الأساسي (USD) *',
                          border: OutlineInputBorder(),
                          prefixText: '\$ ',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _addonCostCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'إضافات فوق السعر',
                          border: OutlineInputBorder(),
                          prefixText: '\$ ',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _addonNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'سبب الإضافة (حالة خاصة، مواد تيتانيوم...)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Row(
                      children: [
                        Checkbox(
                          value: _createInvoice,
                          onChanged: (v) => setState(() => _createInvoice = v ?? true),
                        ),
                        const Text('ترحيل للفاتورة فوراً'),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                  onPressed: () => _submitProcedure(store),
                  icon: const Icon(Icons.add_task_rounded, size: 18),
                  label: const Text('تسجيل الإجراء وترحيله ✅'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Recorded Procedures Table
          const Text(
            'سجل الإجراءات والعمليات المنفذة على هذه العظمة:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),

          procedures.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('لا توجد إجراءات مسجلة لهذه العظمة حتى الآن')))
              : ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: procedures.length,
                  itemBuilder: (context, idx) {
                    final p = procedures[idx];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFF164E63),
                          child: Icon(Icons.healing_rounded, color: Colors.white, size: 18),
                        ),
                        title: Text(p.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          'التثبيت: ${p.implantTypeLabel} | التاريخ: ${p.performedAt.toLocal().toString().split(" ").first}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '\$${(p.totalChargedMinor / 100).toStringAsFixed(2)}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF0F766E)),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              tooltip: 'حذف الإجراء وتصحيح الخطأ',
                              onPressed: () {
                                store.deleteOrthopedicProcedure(p.id);
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }

  void _submitProcedure(ClinicStore store) {
    final title = _procTitleCtrl.text.trim();
    if (title.isEmpty) return;
    final cost = MoneyRules.tryParseMinor(_costCtrl.text.trim()) ?? 0;
    final addon = MoneyRules.tryParseMinor(_addonCostCtrl.text.trim()) ?? 0;

    store.addOrthopedicProcedure(
      patientId: widget.patientId,
      boneId: widget.boneId,
      procedureType: _procedureType,
      title: title,
      implantType: _implantType,
      costMinor: cost,
      addonPriceMinor: addon,
      addonName: _addonNameCtrl.text.trim(),
      shouldInvoice: _createInvoice,
    );

    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم تسجيل الإجراء العظمي بنجاح ✅')),
    );
  }

  // --- Tab 3: Consumables & Profitability ---
  Widget _buildConsumablesTab(
    ClinicStore store,
    List<OrthopedicConsumable> consumables,
    ({int consumablesCostMinor, int netProfitMinor, int revenueMinor}) profit,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Profitability Summary Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF164E63), Color(0xFF0F766E)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildProfitCol('إجمالي الإيرادات', '\$${(profit.revenueMinor / 100).toStringAsFixed(2)}', Colors.white),
                Container(width: 1, height: 40, color: Colors.white30),
                _buildProfitCol('تكلفة المستهلكات', '\$${(profit.consumablesCostMinor / 100).toStringAsFixed(2)}', Colors.amber.shade200),
                Container(width: 1, height: 40, color: Colors.white30),
                _buildProfitCol(
                  'صافي ربح العظمة',
                  '\$${(profit.netProfitMinor / 100).toStringAsFixed(2)}',
                  profit.netProfitMinor >= 0 ? Colors.greenAccent : Colors.redAccent,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Add Consumable Form
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('إخراج مادة / زرعة عظمية مستهلكة 🔩', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 10),
                // Quick Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildMatChip('شريحة تيتانيوم تشريحية LCP', '150.00'),
                      _buildMatChip('برغي قشري 3.5mm Cortical', '20.00'),
                      _buildMatChip('برغي إسفنجي 4.0mm Cancellous', '25.00'),
                      _buildMatChip('مسمار نخاعي IM Nail', '300.00'),
                      _buildMatChip('جبيرة Fiberglass 4 inch', '15.00'),
                      _buildMatChip('أسمنت عظمي Bone Cement', '45.00'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _matNameCtrl,
                        decoration: const InputDecoration(labelText: 'اسم المادة / الزرعة *', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _matQtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'الكمية *', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _matUnitCtrl,
                        decoration: const InputDecoration(labelText: 'الوحدة', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _matCostCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'سعر الوحدة (\$)', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                  onPressed: () => _submitConsumable(store),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('تسجيل إخراج المادة'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Consumables List
          const Text('المواد والزرعات المصروفة على هذه العظمة:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 8),

          consumables.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('لم يتم تسجيل مستهلكات لهذه العظمة')))
              : ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: consumables.length,
                  itemBuilder: (context, idx) {
                    final c = consumables[idx];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.inventory_2_outlined, color: Color(0xFF0F766E)),
                        title: Text('${c.materialName} (x${c.qty} ${c.unit})', style: const TextStyle(fontWeight: FontWeight.bold)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '\$${(c.totalCostMinor / 100).toStringAsFixed(2)}',
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.grey),
                              onPressed: () {
                                store.deleteOrthopedicConsumable(c.id);
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }

  Widget _buildProfitCol(String title, String val, Color color) {
    return Column(
      children: [
        Text(title, style: const TextStyle(color: Colors.white70, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(val, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _buildMatChip(String name, String cost) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ActionChip(
        label: Text(name),
        onPressed: () {
          setState(() {
            _matNameCtrl.text = name;
            _matCostCtrl.text = cost;
          });
        },
      ),
    );
  }

  void _submitConsumable(ClinicStore store) {
    final name = _matNameCtrl.text.trim();
    if (name.isEmpty) return;
    final qty = double.tryParse(_matQtyCtrl.text.trim()) ?? 1.0;
    final cost = MoneyRules.tryParseMinor(_matCostCtrl.text.trim()) ?? 0;

    store.addOrthopedicConsumable(
      patientId: widget.patientId,
      boneId: widget.boneId,
      materialName: name,
      qty: qty,
      unit: _matUnitCtrl.text.trim().isEmpty ? 'قطعة' : _matUnitCtrl.text.trim(),
      unitCostMinor: cost,
    );

    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم تسجيل استهلاك المادة بنجاح ✅')),
    );
  }

  // --- Tab 4: Radiology & Scans ---
  Widget _buildRadiologyTab(ClinicStore store, Patient? patient) {
    final attachments = store.attachmentsFor(widget.patientId);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.camera_alt_outlined, color: Color(0xFF0F766E)),
              const SizedBox(width: 8),
              const Text(
                'صور الأشعة والرنين الخاصة بالمريض:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const Spacer(),
              Text(
                'إجمالي الصور: ${attachments.length}',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 16),

          attachments.isEmpty
              ? Container(
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.broken_image_outlined, size: 48, color: Colors.grey),
                      const SizedBox(height: 12),
                      const Text('لا توجد صور أشعة مرفقة لملف هذا المريض حتى الآن'),
                      const SizedBox(height: 6),
                      Text(
                        'يمكنك إضافة صور الأشعة والملفات من ملف المريض الرئيسي لدراسة خط الكسر والتثبيت.',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    childAspectRatio: 1.1,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: attachments.length,
                  itemBuilder: (context, idx) {
                    final att = attachments[idx];
                    final filename = att['filename'] as String? ?? 'صورة أشعة';
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(
                            color: Colors.black,
                            child: const Center(
                              child: Icon(Icons.image_search_rounded, size: 36, color: Colors.white70),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              color: Colors.black.withValues(alpha: 0.75),
                              child: Text(
                                filename,
                                style: const TextStyle(color: Colors.white, fontSize: 11),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }
}
