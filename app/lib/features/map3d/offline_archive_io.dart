// Native implementation of the offline archive seam.
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'offline_archive_common.dart'
    show hasPmtilesMagic, offlineArchiveFileName;

/// App support directory for local map data. Returns null on web or when
/// platform storage is unavailable, so callers fall back to range reads.
Future<Directory?> offlineArchiveDirectory() async {
  if (kIsWeb) {
    return null;
  }
  try {
    final Directory support = await getApplicationSupportDirectory();
    return await Directory('${support.path}${Platform.pathSeparator}maps')
        .create(recursive: true);
  } catch (_) {
    return null;
  }
}

/// Resolves a `file://` URL for the local archive, but only when the file
/// exists, is non-empty and carries the PMTiles magic. Returns null otherwise.
/// An injected [directory] keeps tests free of platform plugin calls.
Future<String?> offlineArchiveFileUrl({Directory? directory}) async {
  final Directory? dir = directory ?? await offlineArchiveDirectory();
  if (dir == null) {
    return null;
  }
  final File file = File(
    '${dir.path}${Platform.pathSeparator}$offlineArchiveFileName',
  );
  try {
    if (!file.existsSync() || file.lengthSync() <= 0) {
      return null;
    }
    final RandomAccessFile handle = file.openSync();
    try {
      if (!hasPmtilesMagic(handle.readSync(7))) {
        return null;
      }
    } finally {
      handle.closeSync();
    }
    return Uri.file(file.absolute.path).toString();
  } catch (_) {
    return null;
  }
}
