// Web variant of the offline pack: no filesystem, no path_provider and no
// dart:io. Range reads stay the only source, so every action is unsupported.
import 'package:http/http.dart' as http;
import 'package:pontual/features/map3d/offline_archive_common.dart'
    show offlineArchiveRemoteUrl;

import 'offline_pack_state.dart';

/// Creates the unsupported web backend. Parameters mirror the native factory
/// so the shared controller compiles unchanged on both platforms.
OfflinePackBackend createOfflinePackBackend({
  http.Client? client,
  OfflinePackDirectory? directory,
  String url = offlineArchiveRemoteUrl,
  int expectedBytes = offlineArchiveExpectedBytes,
}) {
  return const WebOfflinePackBackend();
}

/// Web backend that never downloads and never touches local storage.
class WebOfflinePackBackend implements OfflinePackBackend {
  /// Creates the unsupported backend.
  const WebOfflinePackBackend();

  @override
  bool get isSupported => false;

  @override
  Future<OfflinePackState> refresh() async =>
      const OfflinePackState(status: OfflinePackStatus.unsupported);

  @override
  Future<void> start(void Function(OfflinePackState) emit) async {
    emit(const OfflinePackState(status: OfflinePackStatus.unsupported));
  }

  @override
  void cancel() {}

  @override
  Future<OfflinePackState> delete() async =>
      const OfflinePackState(status: OfflinePackStatus.unsupported);

  @override
  void dispose() {}
}
