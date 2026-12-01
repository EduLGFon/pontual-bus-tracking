// Persists the minimal trip intent so an interrupted sharing session can be
// offered for resume after the process dies. Versioned JSON in
// shared_preferences, the storage the project already uses.
// PRIVACY: only the line id, label and timestamps are stored; never
// coordinates, server trip ids, or ping history. See ARCHITECTURE.md 13.2.
import 'dart:convert';

import 'package:pontual/domain/trip/trip_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key for the persisted trip intent.
const String tripIntentPrefsKey = 'active_trip_v1';

/// Version written to and required from the stored JSON.
const int _tripIntentVersion = 1;

/// Reads and writes the minimal trip intent. Corrupt or unknown records
/// read as null so a bad write can never block a fresh trip.
class TripIntentStore {
  /// Creates a trip intent store.
  const TripIntentStore();

  /// Returns the stored intent, or null when absent or unusable.
  /// Never throws: storage access and decoding both fail safe to null.
  Future<TripIntent?> read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(tripIntentPrefsKey);
      if (raw == null) {
        return null;
      }
      return _decodeTripIntent(raw);
    } on Object {
      return null;
    }
  }

  /// Persists the intent for a later resume offer.
  Future<void> write(TripIntent intent) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String raw = jsonEncode(<String, Object>{
      'v': _tripIntentVersion,
      'line': intent.lineId,
      'label': intent.lineLabel,
      'startedAtMs': intent.startedAtMs,
      'lastAliveAtMs': intent.lastAliveAtMs,
    });
    await prefs.setString(tripIntentPrefsKey, raw);
  }

  /// Forgets the intent once the trip ends or the user declines resume.
  Future<void> clear() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(tripIntentPrefsKey);
  }
}

/// Decodes raw prefs JSON into an intent, or null when any field is wrong.
/// Never throws so callers can treat the read as best effort.
TripIntent? _decodeTripIntent(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on Object {
    return null;
  }
  if (decoded is! Map<String, dynamic>) {
    return null;
  }
  final Object? version = decoded['v'] as Object?;
  final Object? line = decoded['line'] as Object?;
  final Object? label = decoded['label'] as Object?;
  final Object? startedAtMs = decoded['startedAtMs'] as Object?;
  final Object? lastAliveAtMs = decoded['lastAliveAtMs'] as Object?;
  if (version is! int || version != _tripIntentVersion) {
    return null;
  }
  if (line is! int || line < 1) {
    return null;
  }
  if (label is! String) {
    return null;
  }
  if (startedAtMs is! int || startedAtMs < 0) {
    return null;
  }
  if (lastAliveAtMs is! int || lastAliveAtMs < 0) {
    return null;
  }
  return TripIntent(
    lineId: line,
    lineLabel: label,
    startedAtMs: startedAtMs,
    lastAliveAtMs: lastAliveAtMs,
  );
}
