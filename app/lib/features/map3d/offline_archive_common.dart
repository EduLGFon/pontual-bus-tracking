// Pure, platform-independent parts of the offline archive seam.

/// Name of the optional archive inside the app support `maps` directory.
const String offlineArchiveFileName = 'sao_mateus.pmtiles';

/// Our own static host. Used by the downloader, not by this resolver.
const String offlineArchiveRemoteUrl =
    'https://pontual.spotnik.space/maps/sao_mateus.pmtiles';

/// True when [head] starts with the PMTiles magic bytes.
bool hasPmtilesMagic(List<int> head) {
  return String.fromCharCodes(head.take(7)) == 'PMTiles';
}
