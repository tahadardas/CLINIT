import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // A build-time exception must never paint a red screen over patient data in
  // front of a clinic visitor. This widget is built outside the app's Theme and
  // Localizations, so it stays self-contained.
  ErrorWidget.builder = (details) => Directionality(
        textDirection: TextDirection.rtl,
        child: ColoredBox(
          color: const Color(0xFFF5F8FA),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 40, color: Color(0xFFB42318)),
                  const SizedBox(height: 12),
                  const Text(
                    'تعذر عرض هذا القسم',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Text(
                      kDebugMode ? details.exceptionAsString() : 'أعد فتح الشاشة، وإن تكرر الخطأ راجع الدعم الفني.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
  runApp(const BootstrapApp());
}