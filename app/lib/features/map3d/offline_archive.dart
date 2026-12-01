// Seam for the optional native-only offline PMTiles pack. This API only
// resolves a valid local archive; downloading and deleting live elsewhere.
// dart:io and path_provider are native-only, so pick the platform variant
// the same way diagnostics picks its OS string (see os_info.dart).
export 'offline_archive_common.dart';
export 'offline_archive_io.dart'
    if (dart.library.js_interop) 'offline_archive_web.dart';
