// Native downloader for the optional offline PMTiles pack.
// dart:io and package:http only: no isolate, timer, polling or wake lock.
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:pontual/features/map3d/offline_archive.dart'
    show
        hasPmtilesMagic,
        offlineArchiveDirectory,
        offlineArchiveFileName,
        offlineArchiveRemoteUrl;

import 'offline_pack_state.dart';

/// Creates the platform backend for native builds.
OfflinePackBackend createOfflinePackBackend({
  http.Client? client,
  OfflinePackDirectory? directory,
  String url = offlineArchiveRemoteUrl,
  int expectedBytes = offlineArchiveExpectedBytes,
}) {
  return NativeOfflinePackBackend(
    client: client,
    directory: directory,
    url: url,
    expectedBytes: expectedBytes,
  );
}

/// Streams the archive to `<archive>.part`, then promotes it atomically.
class NativeOfflinePackBackend implements OfflinePackBackend {
  /// Creates a backend. An injected [client] or [directory] keeps tests free
  /// of real network calls and path_provider plugins.
  NativeOfflinePackBackend({
    http.Client? client,
    this.directory,
    this.url = offlineArchiveRemoteUrl,
    this.expectedBytes = offlineArchiveExpectedBytes,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  /// Injected directory override, used by tests instead of path_provider.
  final OfflinePackDirectory? directory;
  final http.Client _client;
  final bool _ownsClient;
  StreamSubscription<List<int>>? _httpSubscription;
  Completer<void>? _activeDone;
  bool _cancelled = false;
  bool _disposed = false;

  /// Remote archive URL.
  final String url;

  /// Expected byte length of a complete archive.
  final int expectedBytes;

  @override
  bool get isSupported => true;

  @override
  Future<OfflinePackState> refresh() async {
    final Directory? dir = await _resolveDirectory();
    if (dir == null) return const OfflinePackState();
    final File file = File(_filePath(dir));
    try {
      if (!file.existsSync()) return const OfflinePackState();
      final int length = file.lengthSync();
      // The served archive follows the newest upstream build, so its
      // size changes between deploys; magic plus a non-empty file is the
      // same check the renderer uses before mounting a local archive.
      if (length <= 0 || !_hasMagic(file)) {
        return const OfflinePackState();
      }
      return OfflinePackState(
        status: OfflinePackStatus.ready,
        bytesReceived: length,
        totalBytes: length,
      );
    } catch (_) {
      // Missing, unreadable or corrupt file: simply not downloaded yet.
      return const OfflinePackState();
    }
  }

  @override
  Future<void> start(void Function(OfflinePackState) emit) async {
    if (_disposed) return;
    cancel();
    _cancelled = false;
    final Directory? dir = await _resolveDirectory();
    if (dir == null) {
      emit(_error('Map storage unavailable'));
      return;
    }
    final File finalFile = File(_filePath(dir));
    final File part = File('${finalFile.path}.part');
    final int offset = _resumableOffset(part);
    final ({
      http.StreamedResponse response,
      int startAt,
      int total,
      bool totalKnown,
    })?
    opened = await _open(offset, emit, part: part);
    if (opened == null) return;
    await _pump(
      opened.response,
      part,
      finalFile,
      opened.startAt,
      opened.total,
      opened.totalKnown,
      emit,
    );
  }

  @override
  void cancel() {
    _cancelled = true;
    final StreamSubscription<List<int>>? sub = _httpSubscription;
    _httpSubscription = null;
    if (sub != null) unawaited(sub.cancel());
    final Completer<void>? done = _activeDone;
    _activeDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  @override
  Future<OfflinePackState> delete() async {
    cancel();
    final Directory? dir = await _resolveDirectory();
    if (dir == null) return _error('Map storage unavailable');
    final File finalFile = File(_filePath(dir));
    final File part = File('${finalFile.path}.part');
    try {
      _discardPart(part);
      if (finalFile.existsSync()) await finalFile.delete();
    } catch (e) {
      return _error(_message(e));
    }
    return const OfflinePackState();
  }

  @override
  void dispose() {
    cancel();
    _disposed = true;
    if (_ownsClient) _client.close();
  }

  Future<Directory?> _resolveDirectory() async {
    final OfflinePackDirectory? injected = directory;
    if (injected != null) return Directory(injected.path);
    return offlineArchiveDirectory();
  }

  String _filePath(Directory dir) =>
      '${dir.path}${Platform.pathSeparator}$offlineArchiveFileName';

  /// Removes a partial archive plus its validator sidecar.
  void _discardPart(File part) {
    try {
      if (part.existsSync()) part.deleteSync();
      final File meta = File('${part.path}.meta');
      if (meta.existsSync()) meta.deleteSync();
    } catch (_) {
      // Best effort; a fresh write truncates the part anyway.
    }
  }

  /// HTTP validator stored with the part, so a resume only appends to the
  /// exact archive it started from. The host rebuilds the archive between
  /// deploys, and mixing two builds would produce a corrupt file.
  String? _readValidator(File part) {
    try {
      final File meta = File('${part.path}.meta');
      if (!meta.existsSync()) return null;
      final String value = meta.readAsStringSync().trim();
      if (value.isEmpty || value.contains('\n') || value.contains('\r')) {
        return null;
      }
      return value;
    } catch (_) {
      return null;
    }
  }

  /// Stores a strong ETag or Last-Modified for the running download. Without
  /// one the next attempt restarts from zero instead of risking a mix.
  void _writeValidator(File part, String? validator) {
    final File meta = File('${part.path}.meta');
    try {
      if (validator == null || validator.isEmpty) {
        if (meta.existsSync()) meta.deleteSync();
        return;
      }
      meta.writeAsStringSync(validator);
    } catch (_) {
      // A missing sidecar only disables resume on the next attempt.
    }
  }

  /// Leaves a non-empty `.part` for resume. A stale or oversized part is
  /// settled by the server: HTTP 416 restarts from zero, and the
  /// Content-Range total is authoritative.
  int _resumableOffset(File part) {
    try {
      if (!part.existsSync()) return 0;
      final int size = part.lengthSync();
      if (size > 0) return size;
      part.deleteSync();
    } catch (_) {
      // A fresh write with FileMode.write truncates the file anyway.
    }
    return 0;
  }

  Future<
    ({http.StreamedResponse response, int startAt, int total, bool totalKnown})?
  >
  _open(
    int offset,
    void Function(OfflinePackState) emit, {
    File? part,
    bool retried416 = false,
  }) async {
    final http.Request request = http.Request('GET', Uri.parse(url));
    if (offset > 0) {
      final String? validator = part == null ? null : _readValidator(part);
      if (validator == null) {
        // Unknown archive behind this part: download from zero so bytes
        // from two different builds never end up in one archive.
        if (part != null) _discardPart(part);
        return _open(0, emit, part: part);
      }
      request.headers['Range'] = 'bytes=$offset-';
      request.headers['If-Range'] = validator;
    }
    final http.StreamedResponse response;
    try {
      response = await _client.send(request);
    } catch (e) {
      emit(_error(_message(e)));
      return null;
    }
    if (_cancelled) {
      await response.stream.drain<void>();
      return null;
    }
    // HTTP 416: the resume offset is past the end of the remote file (stale
    // size). Drop the partial file and retry once from the beginning.
    if (response.statusCode == 416) {
      await response.stream.drain<void>();
      if (part != null) _discardPart(part);
      if (!retried416) {
        return _open(0, emit, part: part, retried416: true);
      }
      emit(_error('Download failed (HTTP 416)'));
      return null;
    }
    if (response.statusCode != 200 && response.statusCode != 206) {
      await response.stream.drain<void>();
      emit(_error('Download failed (HTTP ${response.statusCode})'));
      return null;
    }
    // A 200 ignores our Range: discard the partial bytes and start over.
    final int startAt = response.statusCode == 206 ? offset : 0;
    if (part != null && startAt == 0) {
      // Never leave stale bytes next to a fresh validator: a later resume
      // could append an old build to the new one.
      try {
        if (part.existsSync()) part.deleteSync();
      } catch (_) {
        // The sink truncates the part anyway.
      }
      _writeValidator(part, _validatorOf(response));
    }
    // The served archive is rebuilt from the newest upstream build on
    // every static deploy, so its size is read from the response instead
    // of a baked-in constant. A missing total falls back to the estimate.
    final int? advertised = _totalOf(response, startAt);
    final int total = advertised ?? expectedBytes;
    return (
      response: response,
      startAt: startAt,
      total: total,
      totalKnown: advertised != null,
    );
  }

  Future<void> _pump(
    http.StreamedResponse response,
    File part,
    File finalFile,
    int startAt,
    int total,
    bool totalKnown,
    void Function(OfflinePackState) emit,
  ) async {
    final RandomAccessFile sink;
    try {
      sink = part.openSync(
        mode: startAt > 0 ? FileMode.writeOnlyAppend : FileMode.write,
      );
    } catch (e) {
      await response.stream.drain<void>();
      emit(_error(_message(e)));
      return;
    }
    int received = startAt;
    Object? failure;
    final Completer<void> done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    _activeDone = done;
    emit(
      OfflinePackState(
        status: OfflinePackStatus.downloading,
        bytesReceived: received,
        totalBytes: total,
      ),
    );
    final StreamSubscription<List<int>> sub = response.stream.listen(
      (List<int> chunk) {
        if (_cancelled) return;
        try {
          sink.writeFromSync(chunk);
          received += chunk.length;
          emit(
            OfflinePackState(
              status: OfflinePackStatus.downloading,
              bytesReceived: received,
              totalBytes: total,
            ),
          );
        } catch (e) {
          failure = e;
          finish();
        }
      },
      onError: (Object e, StackTrace stack) {
        failure = e;
        finish();
      },
      onDone: finish,
      cancelOnError: true,
    );
    _httpSubscription = sub;
    await done.future;
    _httpSubscription = null;
    _activeDone = null;
    await sub.cancel();
    sink.closeSync();
    if (_cancelled) return;
    if (failure != null) {
      final Object reason = failure!;
      emit(_error(_message(reason)));
      return;
    }
    await _promote(
      part,
      finalFile,
      emit,
      expectedTotal: totalKnown ? total : null,
    );
  }

  Future<void> _promote(
    File part,
    File finalFile,
    void Function(OfflinePackState) emit, {
    int? expectedTotal,
  }) async {
    final int size;
    try {
      size = part.lengthSync();
    } catch (e) {
      emit(_error(_message(e)));
      return;
    }
    // When the server advertised a total, the bytes on disk must match it
    // exactly so a truncated transfer never reaches the renderer.
    if (expectedTotal != null && size != expectedTotal) {
      emit(_error('Archive size mismatch: $size/$expectedTotal bytes'));
      return;
    }
    if (!_hasMagic(part)) {
      emit(_error('Invalid PMTiles archive'));
      return;
    }
    try {
      if (finalFile.existsSync()) await finalFile.delete();
      await part.rename(finalFile.path);
      _writeValidator(part, null);
    } catch (e) {
      emit(_error(_message(e)));
      return;
    }
    emit(
      OfflinePackState(
        status: OfflinePackStatus.ready,
        bytesReceived: size,
        totalBytes: size,
      ),
    );
  }

  bool _hasMagic(File file) {
    final RandomAccessFile handle = file.openSync(mode: FileMode.read);
    try {
      return hasPmtilesMagic(handle.readSync(7));
    } finally {
      handle.closeSync();
    }
  }

  /// Total archive size from the response, or null when the server sends
  /// neither Content-Range nor Content-Length.
  int? _totalOf(http.StreamedResponse response, int offset) {
    final String? range = _header(response.headers, 'content-range');
    if (range != null) {
      final int? total = int.tryParse(range.split('/').last.trim());
      if (total != null && total > 0) return total;
    }
    final String? length = _header(response.headers, 'content-length');
    if (length != null) {
      final int? parsed = int.tryParse(length);
      if (parsed != null && parsed > 0) return parsed + offset;
    }
    return null;
  }

  /// Strong validator for If-Range, or null when the host sends none.
  String? _validatorOf(http.StreamedResponse response) {
    final String? etag = _header(response.headers, 'etag');
    if (etag != null && etag.isNotEmpty && !etag.startsWith('W/')) {
      return etag;
    }
    final String? modified = _header(response.headers, 'last-modified');
    if (modified != null && modified.isNotEmpty) return modified;
    return null;
  }

  String? _header(Map<String, String> headers, String name) {
    final String? direct = headers[name];
    if (direct != null) return direct;
    for (final MapEntry<String, String> entry in headers.entries) {
      if (entry.key.toLowerCase() == name) return entry.value;
    }
    return null;
  }

  OfflinePackState _error(String message) {
    return OfflinePackState(
      status: OfflinePackStatus.error,
      errorMessage: message,
    );
  }

  String _message(Object error) => error is String ? error : error.toString();
}
