import 'package:flutter/widgets.dart';

/// Single source of truth for "who and what am I working on" inside a patient file.
/// The workspace owns one instance; every tab (dental chart, procedures, lab,
/// appointments, imaging) reads and writes it, so switching tabs never loses the
/// patient, the selected tooth, or the selected procedure and never re-asks for them.
class PatientContext extends ChangeNotifier {
  PatientContext(this.patientId);

  final String patientId;

  int? _tooth;
  String? _procedureId;

  int? get selectedTooth => _tooth;
  String? get selectedProcedureId => _procedureId;

  void selectTooth(int? tooth) {
    if (_tooth == tooth) return;
    _tooth = tooth;
    // A procedure belongs to one tooth: drop it when the tooth changes.
    _procedureId = null;
    notifyListeners();
  }

  void selectProcedure(String? id, {int? tooth}) {
    if (_procedureId == id && (tooth == null || _tooth == tooth)) return;
    _procedureId = id;
    if (tooth != null) _tooth = tooth;
    notifyListeners();
  }
}

class PatientContextScope extends InheritedNotifier<PatientContext> {
  const PatientContextScope({super.key, required PatientContext context, required super.child})
      : super(notifier: context);

  /// The enclosing context, or null when a screen is used outside a patient file
  /// (e.g. the stand-alone dental route).
  static PatientContext? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PatientContextScope>()?.notifier;
}
