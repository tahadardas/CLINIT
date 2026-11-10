/// Specialty SDK & Module Architecture.
/// Implements REQ-MOD-002 & REQ-MOD-005.
library;

/// Specification interface for modular clinic specialties.
abstract class SpecialtyModule {
  const SpecialtyModule();

  /// Unique identifier of the specialty module (e.g. 'dental', 'orthopedics').
  String get moduleId;

  /// Semantic version of this specialty module implementation.
  String get semanticVersion;

  /// Semantic versions of the core platform compatible with this module.
  List<String> get compatibleCoreVersions;

  /// Modules that must be active for this module to function.
  List<String> get dependencyModules;

  /// Permissions introduced by this specialty module.
  List<String> get declaredPermissions;

  /// Clinical data resources declared (e.g. 'dental_findings', 'orthopedic_bones').
  List<String> get clinicalResources;

  /// Clinical form definition codes registered by this module.
  List<String> get formDefinitions;

  /// Report definitions offered by this specialty.
  List<String> get reportDefinitions;

  /// Workflow action keys supported.
  List<String> get workflowActions;

  /// License entitlement flag required to enable this module.
  String get licenseEntitlement;

  /// Localized Arabic & English display names and descriptions.
  Map<String, String> get localizedLabels;

  /// Cryptographic signature of this module's manifest (empty for built-in core modules).
  String get signedManifest;

  /// Whether this module is currently enabled for clinical workflows.
  bool get isEnabled => true;
}

/// Dental Medicine Specialty Module Implementation.
class DentalSpecialtyModule extends SpecialtyModule {
  const DentalSpecialtyModule();

  @override
  String get moduleId => 'dental';

  @override
  String get semanticVersion => '1.2.0';

  @override
  List<String> get compatibleCoreVersions => const ['1.0.0', '1.1.0', '2.0.0'];

  @override
  List<String> get dependencyModules => const [];

  @override
  List<String> get declaredPermissions => const [
        'dental:view',
        'dental:create',
        'dental:edit',
        'dental:delete',
      ];

  @override
  List<String> get clinicalResources => const [
        'dental_findings',
        'dental_procedures',
        'dental_lab_orders',
        'procedure_consumables',
      ];

  @override
  List<String> get formDefinitions => const ['DENTAL-INTAKE'];

  @override
  List<String> get reportDefinitions => const [
        'dental_procedures_summary',
        'dental_lab_orders_report',
        'dental_consumables_breakdown',
      ];

  @override
  List<String> get workflowActions => const [
        'plan_procedure',
        'complete_procedure',
        'order_dental_lab',
        'log_consumable',
      ];

  @override
  String get licenseEntitlement => 'specialty:dental';

  @override
  Map<String, String> get localizedLabels => const {
        'name_ar': 'طب وجراحة الأسنان',
        'name_en': 'Dentistry & Oral Surgery',
        'description_ar': 'مخطط الأسنان التفاعلي، خطط العلاج، المخابر السنية والمستهلكات.',
        'description_en': 'Interactive odontogram, treatment plans, dental labs and consumables.',
      };

  @override
  String get signedManifest => 'core_builtin_dental_manifest_v1';
}

/// Orthopedics & Musculoskeletal Specialty Module Implementation.
class OrthopedicsSpecialtyModule extends SpecialtyModule {
  const OrthopedicsSpecialtyModule();

  @override
  String get moduleId => 'orthopedics';

  @override
  String get semanticVersion => '1.0.0';

  @override
  List<String> get compatibleCoreVersions => const ['1.0.0', '1.1.0', '2.0.0'];

  @override
  List<String> get dependencyModules => const [];

  @override
  List<String> get declaredPermissions => const [
        'orthopedics:view',
        'orthopedics:create',
        'orthopedics:edit',
        'orthopedics:delete',
      ];

  @override
  List<String> get clinicalResources => const [
        'orthopedic_bones',
        'orthopedic_procedures',
        'orthopedic_consumables',
      ];

  @override
  List<String> get formDefinitions => const ['ORTHO-EXAM'];

  @override
  List<String> get reportDefinitions => const [
        'orthopedic_surgeries_summary',
        'bone_fractures_report',
        'orthopedic_implants_and_profitability',
      ];

  @override
  List<String> get workflowActions => const [
        'record_fracture',
        'record_reduction',
        'record_orif',
        'record_cast',
        'log_implants',
        'evaluate_healing',
      ];

  @override
  String get licenseEntitlement => 'specialty:orthopedics';

  @override
  Map<String, String> get localizedLabels => const {
        'name_ar': 'طب وجراحة العظام والمفاصل',
        'name_en': 'Orthopedic Surgery & Traumatology',
        'description_ar': 'مخطط الهيكل العظمي التفاعلي، تشخيص الكسور، العمليات الجراحية، الزرعات والمستهلكات.',
        'description_en': 'Interactive skeletal chart, fracture classification, surgical procedures, implants and consumables.',
      };

  @override
  String get signedManifest => 'core_builtin_orthopedics_manifest_v1';
}

/// Registry and loader for available specialty modules.
class SpecialtyRegistry {
  SpecialtyRegistry._();

  static final SpecialtyRegistry instance = SpecialtyRegistry._();

  final Map<String, SpecialtyModule> _modules = {
    'dental': const DentalSpecialtyModule(),
    'orthopedics': const OrthopedicsSpecialtyModule(),
  };

  /// Returns all registered specialty modules.
  List<SpecialtyModule> get modules => _modules.values.toList();

  /// Looks up a specialty module by ID.
  SpecialtyModule? get(String moduleId) => _modules[moduleId];

  /// Checks if a specialty module is registered.
  bool hasModule(String moduleId) => _modules.containsKey(moduleId);

  /// Registers a custom specialty module.
  void register(SpecialtyModule module) {
    _modules[module.moduleId] = module;
  }
}
