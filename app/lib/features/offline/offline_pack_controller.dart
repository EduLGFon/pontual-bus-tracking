// Controller facade shared by both platforms. The conditional import keeps
// dart:io and path_provider out of the web build entirely.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'offline_pack_io.dart'
    if (dart.library.js_interop) 'offline_pack_web.dart'
    show createOfflinePackBackend;
import 'offline_pack_state.dart';

/// Drives the offline pack from the settings screen. Only the active HTTP
/// stream can run; there is no timer, polling or background work.
class OfflinePackController extends Notifier<OfflinePackState> {
  /// Creates a controller; [backend] is injectable for tests.
  OfflinePackController({OfflinePackBackend? backend})
    : _backendOverride = backend;

  final OfflinePackBackend? _backendOverride;
  OfflinePackBackend? _activeBackend;
  bool _disposed = false;
  bool _starting = false;

  @override
  OfflinePackState build() {
    _disposed = false;
    final OfflinePackBackend backend =
        _activeBackend ?? _backendOverride ?? createOfflinePackBackend();
    if (_activeBackend == null) {
      _activeBackend = backend;
      ref.onDispose(() {
        _disposed = true;
        backend.dispose();
      });
    }
    return backend.isSupported
        ? const OfflinePackState()
        : const OfflinePackState(status: OfflinePackStatus.unsupported);
  }

  /// Re-reads disk state. A valid final archive becomes `ready`; otherwise
  /// the state is `idle`. No network call is made.
  Future<void> refresh() async {
    final OfflinePackBackend? backend = _activeBackend;
    if (backend == null ||
        _disposed ||
        !backend.isSupported ||
        state.status == OfflinePackStatus.downloading) {
      return;
    }
    state = await backend.refresh();
  }

  /// Starts or resumes the download. Repeated calls while running are ignored.
  Future<void> start() async {
    final OfflinePackBackend? backend = _activeBackend;
    if (backend == null || _disposed || !backend.isSupported || _starting) {
      return;
    }
    _starting = true;
    try {
      await backend.start(_emit);
    } finally {
      _starting = false;
    }
  }

  /// Stops the stream and keeps the partial file for a later resume.
  void cancel() {
    _activeBackend?.cancel();
    if (state.status == OfflinePackStatus.downloading) {
      state = state.copyWith(status: OfflinePackStatus.idle, clearError: true);
    }
  }

  /// Deletes the archive and its partial file, falling back to range reads.
  Future<void> delete() async {
    final OfflinePackBackend? backend = _activeBackend;
    if (backend == null || _disposed || !backend.isSupported) return;
    state = await backend.delete();
  }

  void _emit(OfflinePackState value) {
    if (!_disposed) state = value;
  }
}

/// Controller for the settings screen. Overridable in tests.
final NotifierProvider<OfflinePackController, OfflinePackState>
offlinePackProvider = NotifierProvider<OfflinePackController, OfflinePackState>(
  () => OfflinePackController(),
);
