// Web variant: no filesystem and no path_provider plugin. Range reads stay
// the only source on web, so the seam always resolves to no local archive.
/// Placeholder keeping the call signature uniform with the native variant.
class Directory {
  /// Creates the placeholder with a path string.
  const Directory(this.path);

  /// Path supplied by the caller; never used to read a file on web.
  final String path;
}

/// Web never has a local map archive.
Future<Directory?> offlineArchiveDirectory() async => null;

/// Web always uses the remote PMTiles range reads.
Future<String?> offlineArchiveFileUrl({Directory? directory}) async => null;
