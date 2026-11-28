// Opt-in 3D map mode preference. Local only, persisted in shared_preferences.
// 2D stays the default; 3D is mounted lazily by the line screen.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The two map engines the line screen can mount. Only one is mounted at a
/// time; switching disposes the other.
enum MapMode {
  /// Flat 2D map (default).
  flat,

  /// Opt-in 3D map.
  threeD,
}

/// Storage key for the persisted preference.
const String mapModeKey = 'map_mode_v1';

/// Reads and writes the persisted map mode.
class MapModeStore {
  /// Creates the store.
  const MapModeStore();

  /// Reads the mode, defaulting to [MapMode.flat].
  Future<MapMode> read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(mapModeKey);
      if (raw == MapMode.threeD.name) {
        return MapMode.threeD;
      }
      return MapMode.flat;
    } on Object {
      return MapMode.flat;
    }
  }

  /// Persists [mode].
  Future<void> write(MapMode mode) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(mapModeKey, mode.name);
    } on Object {
      // In-memory state still applies for this run.
    }
  }
}

/// Provider for the store, overridable in tests with a fake.
final Provider<MapModeStore> mapModeStoreProvider = Provider<MapModeStore>(
  (Ref ref) => const MapModeStore(),
);

/// Notifier holding the current map mode, persisted across runs.
class MapModeNotifier extends Notifier<MapMode> {
  /// Creates the notifier, optionally backed by an injected store.
  MapModeNotifier([this._injectedStore]);

  final MapModeStore? _injectedStore;

  MapModeStore get _store => _injectedStore ?? ref.read(mapModeStoreProvider);

  bool _explicit = false;

  late final Future<void> _readyFuture;

  /// Completes once the persisted value has been hydrated (or failed).
  Future<void> get ready => _readyFuture;

  @override
  MapMode build() {
    _readyFuture = _load();
    unawaited(_readyFuture);
    return MapMode.flat;
  }

  Future<void> _load() async {
    try {
      final MapMode loaded = await _store.read();
      if (!_explicit) {
        state = loaded;
      }
    } on Object {
      // Default stays flat when prefs are unavailable.
    }
  }

  /// Sets the mode and persists it. Wins over a late hydrate.
  Future<void> set(MapMode mode) async {
    _explicit = true;
    state = mode;
    await _store.write(mode);
  }

  /// Alias matching the common setter naming.
  Future<void> setMode(MapMode mode) => set(mode);
}

/// Provides the current map mode.
final NotifierProvider<MapModeNotifier, MapMode> mapModeProvider =
    NotifierProvider<MapModeNotifier, MapMode>(MapModeNotifier.new);
