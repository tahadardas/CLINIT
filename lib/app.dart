import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'domain/models.dart';
import 'platform/flutter_gateway.dart';
import 'screens/home_shell.dart';
import 'screens/startup_pages.dart';
import 'services/backup_service.dart';
import 'services/sync_service.dart';
import 'storage/clinic_store.dart';
import 'storage/database.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

/// Owns the process-wide services and forwards their notifications to the widget
/// tree, so a screen never has to thread the store through its constructors.
class AppController extends ChangeNotifier {
  AppController({required this.store, SyncService? sync, BackupService? backup, this.autoStartSync = true})
      : sync = sync ?? SyncService(store: store),
        backup = backup ?? BackupService(store) {
    store.addListener(_forward);
    this.sync.addListener(_forward);
    _themeMode = _readThemeMode();
  }

  final ClinicStore store;
  final SyncService sync;
  final BackupService backup;
  final bool autoStartSync;

  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;
  bool _disposed = false;

  String _routeId = '/dashboard';
  String get routeId => _routeId;

  String? _activePatientId;
  String? get activePatientId => _activePatientId;

  Patient? get activePatient => _activePatientId == null ? null : store.patientById(_activePatientId!);

  void setActivePatient(String? id) {
    if (_activePatientId == id) return;
    _activePatientId = id;
    notifyListeners();
  }

  /// Shell-level navigation. Detail screens use the Navigator instead.
  void openRoute(String id) {
    if (_routeId == id) return;
    _routeId = id;
    notifyListeners();
  }

  static Future<AppController> boot({DatabaseGateway? gateway, bool autoStartSync = true}) async {
    final store = await ClinicStore.boot(gateway ?? FlutterGateway());
    final controller = AppController(store: store, autoStartSync: autoStartSync);
    await controller.resumeSync();
    return controller;
  }

  void _forward() {
    if (!_disposed) {
      notifyListeners();
      if (sync.isRunning && store.hasPendingOutbox) {
        sync.triggerSyncDebounced();
      }
    }
  }

  ThemeMode _readThemeMode() => switch (store.getSetting('ui_theme_mode')) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    store.setSetting('ui_theme_mode', mode.name);
    notifyListeners();
  }

  /// The LAN listener is device-scoped, so it runs as soon as the clinic exists and
  /// the owner enabled replication — a paired device must be able to catch up
  /// before anyone signs in.
  Future<void> resumeSync() async {
    if (!autoStartSync || !store.configured || !store.syncEnabled || sync.isRunning) return;
    try {
      await sync.start();
    } catch (_) {
      // A busy port or an unavailable multicast group must not block the clinic.
      // The sync screen surfaces the reason and offers a manual retry.
    }
  }

  Future<void> signIn(String userId, String password) async {
    await store.login(userId, password);
    await resumeSync();
  }

  void signOut() => store.logout();

  @override
  void dispose() {
    _disposed = true;
    store.removeListener(_forward);
    sync.removeListener(_forward);
    unawaited(sync.stop());
    store.close();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppController> {
  const AppScope({super.key, required AppController controller, required super.child})
      : super(notifier: controller);

  static AppController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope مفقود فوق هذا المسار');
    return scope!.notifier!;
  }

  static AppController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

class ClinicApp extends StatelessWidget {
  const ClinicApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: controller,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => MaterialApp(
          title: 'CLINIT | إدارة العيادات',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: ClinicTheme.light(),
          darkTheme: ClinicTheme.dark(),
          themeMode: controller.themeMode,
          // Large system font sizes are honoured up to 1.6x; beyond that dense clinical
          // forms cannot stay usable on a 360dp phone.
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.6,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          home: const RootGate(),
        ),
      ),
    );
  }
}

class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    if (!controller.store.configured) return const FirstRunPage();
    if (!controller.store.isLoggedIn) return const LoginPage();
    return const HomeShell();
  }
}

/// Bootstraps the encrypted database before any clinic widget is built. A failure
/// here is fatal by design: opening with a substitute key would destroy data.
class BootstrapApp extends StatefulWidget {
  const BootstrapApp({super.key});

  @override
  State<BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<BootstrapApp> {
  AppController? _controller;
  Object? _error;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    setState(() {
      _error = null;
      _retrying = true;
    });
    try {
      final controller = await AppController.boot();
      if (!mounted) {
        controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _retrying = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _retrying = false;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null) return ClinicApp(controller: controller);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ClinicTheme.light(),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child ?? const SizedBox.shrink()),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: _error == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.local_hospital_outlined, size: 52, color: context.tokens.primary),
                        const SizedBox(height: 18),
                        Text('CLINIT', style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 8),
                        Text(
                          'جارٍ فتح قاعدة البيانات المشفرة',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.tokens.inkMuted),
                        ),
                        const SizedBox(height: 22),
                        const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4)),
                      ],
                    )
                  : ErrorView(
                      title: 'تعذر فتح قاعدة البيانات المشفرة',
                      message: describeError(_error!),
                      onRetry: _retrying ? null : _boot,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}