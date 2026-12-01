// Log wrapper. Debug builds are verbose; release builds keep warnings and
// errors in an in-memory ring buffer and a persisted append-only list that
// is uploaded to our first-party server when the user opts in.
// PRIVACY: never log coordinates, tokens, session or user ids.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Log severity levels.
enum LogLevel {
  /// Verbose tracing for debug builds.
  debug,

  /// Noteworthy events for debug builds.
  info,

  /// Kept in the ring buffer.
  warning,

  /// Kept in the ring buffer.
  error,
}

/// Bounded in-memory record of one log line.
class LogRecord {
  /// Creates a log record.
  const LogRecord(this.level, this.message, this.context);

  /// Severity of the record.
  final LogLevel level;

  /// Short static message with no personal data.
  final String message;

  /// Optional safe context (route names, status codes, durations only).
  final String context;
}

/// Application logger with a redaction-by-construction API.
class Log {
  Log._();

  static const int _ringCap = 200;
  static final List<LogRecord> _ring = <LogRecord>[];
  static const String _persistKey = 'diag_logs_v1';
  static const int _persistCap = 500;
  static final List<String> _pendingPersist = <String>[];

  // Serializes persisted writes so concurrent warnings never clobber
  // each other (read-modify-write chain).
  static Future<void> _persistChain = Future<void>.value();

  static Future<SharedPreferences> Function() _prefsProvider =
      SharedPreferences.getInstance;

  /// Overrides the SharedPreferences provider for tests.
  @visibleForTesting
  static void setPrefsProviderForTest(
    Future<SharedPreferences> Function() provider,
  ) {
    _prefsProvider = provider;
  }

  /// Resets the SharedPreferences provider after tests.
  @visibleForTesting
  static void resetPrefsProviderForTest() {
    _prefsProvider = SharedPreferences.getInstance;
  }

  /// Recent warnings and errors, newest last. For on-device debugging only.
  static List<LogRecord> get recent => List<LogRecord>.unmodifiable(_ring);

  /// Appends a record to the persisted list (best effort, never throws).
  /// Writes are serialized through [_persistChain] to avoid clobbering.
  static void _persist(LogRecord record) {
    final String encoded = jsonEncode(<String, dynamic>{
      'l': record.level == LogLevel.warning ? 'w' : 'e',
      'm': record.message,
      'c': record.context,
      't': DateTime.now().millisecondsSinceEpoch,
    });
    _persistChain = _persistChain.then((_) async {
      _pendingPersist.add(encoded);
      while (_pendingPersist.length > _persistCap) {
        _pendingPersist.removeAt(0);
      }
      try {
        final SharedPreferences prefs = await _prefsProvider();
        final List<String> raw =
            prefs.getStringList(_persistKey) ?? const <String>[];
        final List<String> next = List<String>.from(raw);
        next.addAll(_pendingPersist);
        while (next.length > _persistCap) {
          next.removeRange(0, next.length - _persistCap);
        }
        await prefs.setStringList(_persistKey, next);
        _pendingPersist.clear();
      } on Object {
        // Keep pending records for the next persist attempt.
      }
    });
  }

  /// Test-only hook to await the serialized persist chain.
  @visibleForTesting
  static Future<void> flushPersistForTest() => _persistChain;

  /// Reads persisted records.
  static Future<List<Map<String, dynamic>>> readPersisted() async {
    try {
      final SharedPreferences prefs = await _prefsProvider();
      final List<String> raw =
          prefs.getStringList(_persistKey) ?? const <String>[];
      final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
      for (final String s in raw) {
        try {
          final Object? decoded = jsonDecode(s);
          if (decoded is Map<String, dynamic>) {
            out.add(decoded);
          } else if (decoded is Map) {
            out.add(Map<String, dynamic>.from(decoded));
          }
        } on Object {
          // Skip malformed record, keep others.
        }
      }
      return out;
    } on Object {
      return const <Map<String, dynamic>>[];
    }
  }

  /// Clears persisted records after a successful upload.
  static Future<void> clearPersisted() async {
    final Completer<void> done = Completer<void>();
    _persistChain = _persistChain
        .then((_) async {
          // SECURITY: drop pending records inside the chain so a later
          // persist cannot re-write data from before an opt-out clear.
          _pendingPersist.clear();
          try {
            final SharedPreferences prefs = await _prefsProvider();
            await prefs.remove(_persistKey);
          } on Object {
            // Ignore.
          }
        })
        .then(done.complete, onError: done.completeError);
    return done.future;
  }

  /// Removes only the first [count] persisted records, keeping any appended
  /// since the snapshot was taken (cap 500 stays). Pending writes from
  /// failed persists are dropped conservatively with this clear.
  static Future<void> clearPersistedUpTo(int count) async {
    if (count <= 0) return;
    final Completer<void> done = Completer<void>();
    _persistChain = _persistChain
        .then((_) async {
          // Conservative: any pending record from before this clear is
          // dropped with the uploaded slice; see clearPersisted().
          _pendingPersist.clear();
          try {
            final SharedPreferences prefs = await _prefsProvider();
            final List<String> raw =
                prefs.getStringList(_persistKey) ?? const <String>[];
            if (raw.isEmpty) return;
            if (count >= raw.length) {
              await prefs.remove(_persistKey);
              return;
            }
            await prefs.setStringList(_persistKey, raw.sublist(count));
          } on Object {
            // Ignore.
          }
        })
        .then(done.complete, onError: done.completeError);
    return done.future;
  }

  /// Clears the ring buffer. Used by tests.
  @visibleForTesting
  static void clearForTest() {
    _ring.clear();
    _pendingPersist.clear();
  }

  /// Logs a debug line (debug builds only).
  static void d(String message, [String context = '']) {
    if (kDebugMode) {
      debugPrint('D $message $context');
    }
  }

  /// Logs an informational line (debug builds only).
  static void i(String message, [String context = '']) {
    if (kDebugMode) {
      debugPrint('I $message $context');
    }
  }

  /// Logs a warning, kept in the ring buffer.
  static void w(String message, [String context = '']) {
    _push(LogRecord(LogLevel.warning, message, context));
    if (kDebugMode) {
      debugPrint('W $message $context');
    }
  }

  /// Logs an error, kept in the ring buffer.
  static void e(String message, [String context = '']) {
    _push(LogRecord(LogLevel.error, message, context));
    if (kDebugMode) {
      debugPrint('E $message $context');
    }
  }

  static void _push(LogRecord record) {
    _ring.add(record);
    while (_ring.length > _ringCap) {
      _ring.removeAt(0);
    }
    if (record.level == LogLevel.warning || record.level == LogLevel.error) {
      _persist(record);
    }
  }
}
