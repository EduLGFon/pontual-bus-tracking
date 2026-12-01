// Platform-independent state and backend contract for the offline map pack.
// No dart:io, path_provider or network call belongs in this file.

/// Lifecycle of the optional native-only PMTiles pack.
enum OfflinePackStatus {
  /// No usable archive on disk and no download running.
  idle,

  /// Bytes are being appended to the `.part` file.
  downloading,

  /// A valid archive is on disk; the renderer may use it.
  ready,

  /// The last operation failed. The `.part` file stays for a retry.
  error,

  /// Web has no local archive: range reads are the only source.
  unsupported,
}

/// Immutable snapshot of the offline pack, consumed by the settings UI.
class OfflinePackState {
  /// Creates a snapshot.
  const OfflinePackState({
    this.status = OfflinePackStatus.idle,
    this.bytesReceived = 0,
    this.totalBytes = 0,
    this.errorMessage,
  });

  /// Current lifecycle stage.
  final OfflinePackStatus status;

  /// Bytes present on disk, including a resumable partial download.
  final int bytesReceived;

  /// Expected total, from response headers or the known remote size.
  final int totalBytes;

  /// Short, user-facing reason for [OfflinePackStatus.error].
  final String? errorMessage;

  /// Fraction downloaded, clamped to 0..1. Zero when the total is unknown.
  double get progress {
    if (totalBytes <= 0) return 0;
    final double value = bytesReceived / totalBytes;
    if (value < 0) return 0;
    if (value > 1) return 1;
    return value;
  }

  /// Returns a copy with selected fields replaced.
  OfflinePackState copyWith({
    OfflinePackStatus? status,
    int? bytesReceived,
    int? totalBytes,
    String? errorMessage,
    bool clearError = false,
  }) {
    return OfflinePackState(
      status: status ?? this.status,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      totalBytes: totalBytes ?? this.totalBytes,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is OfflinePackState &&
        other.status == status &&
        other.bytesReceived == bytesReceived &&
        other.totalBytes == totalBytes &&
        other.errorMessage == errorMessage;
  }

  @override
  int get hashCode =>
      Object.hash(status, bytesReceived, totalBytes, errorMessage);
}

/// Fallback estimate of the remote archive size, used only when the server
/// omits Content-Length/Content-Range and for progress display. The deploy
/// rebuilds the archive from the newest Protomaps build, so this is not a
/// validation gate; the downloader trusts the served total.
const int offlineArchiveExpectedBytes = 43618805;

/// Path-only directory seam. Native code turns it into a `dart:io Directory`;
/// the shared controller stays free of platform types.
class OfflinePackDirectory {
  /// Creates a handle for [path].
  const OfflinePackDirectory(this.path);

  /// Absolute directory path used for the archive and its `.part` file.
  final String path;
}

/// Platform implementation used by [OfflinePackController].
abstract class OfflinePackBackend {
  /// Whether this platform can keep the archive on disk.
  bool get isSupported;

  /// Inspects the final file without network I/O.
  Future<OfflinePackState> refresh();

  /// Downloads from zero or resumes, reporting each progress step through
  /// [emit]. Completes on success, cancellation or failure.
  Future<void> start(void Function(OfflinePackState) emit);

  /// Stops the active HTTP stream and keeps the `.part` file.
  void cancel();

  /// Deletes the final file, the `.part` file and its validator sidecar.
  Future<OfflinePackState> delete();

  /// Stops any active stream and releases resources owned by the backend.
  void dispose();
}
