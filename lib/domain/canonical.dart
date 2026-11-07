import 'dart:convert';

/// Deterministic canonical serialization used before signing.
/// JSON object keys are sorted recursively; arrays preserve order.
String canonicalJson(Object? value) {
  final buffer = StringBuffer();
  _write(value, buffer);
  return buffer.toString();
}

void _write(Object? value, StringBuffer buffer) {
  if (value == null) {
    buffer.write('null');
  } else if (value is bool) {
    buffer.write(value ? 'true' : 'false');
  } else if (value is num) {
    buffer.write(value is int ? value.toString() : _number(value.toDouble()));
  } else if (value is String) {
    buffer.write(jsonEncode(value));
  } else if (value is List) {
    buffer.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) buffer.write(',');
      _write(value[i], buffer);
    }
    buffer.write(']');
  } else if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    buffer.write('{');
    var first = true;
    for (final key in keys) {
      if (!first) buffer.write(',');
      first = false;
      buffer.write(jsonEncode(key));
      buffer.write(':');
      _write(value[key], buffer);
    }
    buffer.write('}');
  } else {
    throw ArgumentError('Unsupported canonical value: ${value.runtimeType}');
  }
}

String _number(double v) {
  if (v.isNaN || v.isInfinite) throw ArgumentError('Non-finite number');
  if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
  return v.toString();
}

String hexEncode(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> hexDecode(String hex) {
  if (hex.length % 2 != 0) throw const FormatException('Invalid hex');
  final out = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    out.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return out;
}
