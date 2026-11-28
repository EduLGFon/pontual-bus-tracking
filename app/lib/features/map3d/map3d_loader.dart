// ignore_for_file: public_member_api_docs

// Caches the deferred MapLibre library load across rebuilds.
class Map3dLoader {
  Future<void>? _future;

  Future<void> load(Future<void> Function() loader) {
    if (_future != null) {
      return _future!;
    }
    _future = loader();
    return _future!;
  }

  void reset() {
    _future = null;
  }
}
