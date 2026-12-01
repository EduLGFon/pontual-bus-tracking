// Native offline pack service: resume, validation, cancellation and delete.
// A fake http client and a temp directory replace the network and plugins.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pontual/features/map3d/offline_archive_common.dart'
    show offlineArchiveFileName;
import 'package:pontual/features/offline/offline_pack.dart';
import 'package:pontual/features/offline/offline_pack_web.dart' as web;

final Uint8List archive = Uint8List.fromList(<int>[
  ...'PMTiles'.codeUnits,
  ...List<int>.generate(19, (int i) => i + 1),
]);

typedef _Responder = http.StreamedResponse Function(http.BaseRequest request);

class _FakePackClient extends http.BaseClient {
  _FakePackClient(this._responder);

  final _Responder _responder;
  final List<http.BaseRequest> requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return _responder(request);
  }
}

http.StreamedResponse _response(
  List<int> body,
  int status, {
  Map<String, String> headers = const <String, String>{},
}) {
  return http.StreamedResponse(
    Stream<List<int>>.value(body),
    status,
    headers: headers,
  );
}

void main() {
  late Directory tempDir;
  late OfflinePackBackend backend;

  File finalFile() => File('${tempDir.path}/$offlineArchiveFileName');
  File partFile() => File('${finalFile().path}.part');
  File partMetaFile() => File('${partFile().path}.meta');

  /// Seeds a resumable part with the HTTP validator the backend stores.
  void seedPart(List<int> bytes, {String validator = '"v1"'}) {
    partFile().writeAsBytesSync(bytes);
    partMetaFile().writeAsStringSync(validator);
  }

  OfflinePackBackend makeBackend(http.BaseClient client, {int? expectedBytes}) {
    backend = createOfflinePackBackend(
      client: client,
      directory: OfflinePackDirectory(tempDir.path),
      expectedBytes: expectedBytes ?? archive.length,
    );
    return backend;
  }

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('pontual-offline-pack-');
  });

  tearDown(() {
    backend.dispose();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('fresh download verifies magic and promotes the part file', () async {
    final _FakePackClient client = _FakePackClient(
      (_) => _response(
        archive,
        200,
        headers: <String, String>{
          'content-length': '${archive.length}',
          'etag': '"v1"',
        },
      ),
    );
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(client.requests.single.headers['Range'], isNull);
    expect(states.first.status, OfflinePackStatus.downloading);
    expect(states.last.status, OfflinePackStatus.ready);
    expect(states.last.totalBytes, archive.length);
    expect(finalFile().readAsBytesSync(), archive);
    expect(partFile().existsSync(), isFalse);
    expect(partMetaFile().existsSync(), isFalse);
  });

  test('resume sends a Range header and uses Content-Range total', () async {
    seedPart(archive.sublist(0, 4));
    final _FakePackClient client = _FakePackClient((http.BaseRequest req) {
      expect(req.headers['Range'], 'bytes=4-');
      expect(req.headers['If-Range'], '"v1"');
      return _response(
        archive.sublist(4),
        206,
        headers: <String, String>{
          'Content-Range': 'bytes 4-${archive.length - 1}/${archive.length}',
          'content-length': '${archive.length - 4}',
        },
      );
    });
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(states.last.status, OfflinePackStatus.ready);
    expect(states.last.totalBytes, archive.length);
    expect(finalFile().readAsBytesSync(), archive);
  });

  test('a 200 reply restarts when the server ignores Range', () async {
    seedPart(archive.sublist(0, 4));
    final _FakePackClient client = _FakePackClient((http.BaseRequest req) {
      expect(req.headers['Range'], 'bytes=4-');
      return _response(
        archive,
        200,
        headers: <String, String>{'content-length': '${archive.length}'},
      );
    });
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(states.last.status, OfflinePackStatus.ready);
    expect(states.last.totalBytes, archive.length);
    expect(finalFile().readAsBytesSync(), archive);
  });

  test('cancel stops the stream and keeps the partial file', () async {
    final StreamController<List<int>> body = StreamController<List<int>>();
    addTearDown(() => unawaited(body.close()));
    final _FakePackClient client = _FakePackClient(
      (_) => http.StreamedResponse(body.stream, 200),
    );
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    final Future<void> running = backend.start(states.add);
    body.add(archive.sublist(0, 8));
    await Future<void>.delayed(Duration.zero);
    backend.cancel();
    await running;

    expect(partFile().readAsBytesSync(), archive.sublist(0, 8));
    expect(finalFile().existsSync(), isFalse);
    expect(states.last.status, OfflinePackStatus.downloading);
  });

  test('invalid PMTiles magic is rejected without promotion', () async {
    final Uint8List corrupt = Uint8List.fromList(<int>[
      ...'XXXXXXX'.codeUnits,
      ...archive.sublist(7),
    ]);
    final _FakePackClient client = _FakePackClient(
      (_) => _response(corrupt, 200),
    );
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(states.last.status, OfflinePackStatus.error);
    expect(states.last.errorMessage, contains('PMTiles'));
    expect(finalFile().existsSync(), isFalse);
    expect(partFile().readAsBytesSync(), corrupt);
  });

  test('a short body is rejected against the advertised total', () async {
    final List<int> shortArchive = archive.sublist(0, archive.length - 3);
    final _FakePackClient client = _FakePackClient(
      (_) => _response(
        shortArchive,
        200,
        headers: <String, String>{'content-length': '${archive.length}'},
      ),
    );
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(states.last.status, OfflinePackStatus.error);
    expect(states.last.errorMessage, contains('mismatch'));
    expect(finalFile().existsSync(), isFalse);
    expect(partFile().readAsBytesSync(), shortArchive);
  });

  test('delete removes the archive, the part and its validator', () async {
    final _FakePackClient client = _FakePackClient(
      (_) => _response(archive, 200),
    );
    makeBackend(client);
    finalFile().writeAsBytesSync(archive);
    seedPart(archive.sublist(0, 4));

    final OfflinePackState state = await backend.delete();

    expect(state.status, OfflinePackStatus.idle);
    expect(finalFile().existsSync(), isFalse);
    expect(partFile().existsSync(), isFalse);
    expect(partMetaFile().existsSync(), isFalse);
  });

  test('refresh reports ready only for a valid final archive', () async {
    makeBackend(_FakePackClient((_) => _response(archive, 200)));
    final OfflinePackState missing = await backend.refresh();
    expect(missing.status, OfflinePackStatus.idle);
    expect(missing.bytesReceived, 0);
    expect(missing.totalBytes, 0);
    expect(missing.errorMessage, isNull);

    finalFile().writeAsBytesSync(archive);
    final OfflinePackState ready = await backend.refresh();
    expect(ready.status, OfflinePackStatus.ready);
    expect(ready.bytesReceived, archive.length);

    finalFile().writeAsBytesSync(<int>[1, 2, 3]);
    final OfflinePackState corrupt = await backend.refresh();
    expect(corrupt.status, OfflinePackStatus.idle);
    expect(corrupt.bytesReceived, 0);
    expect(corrupt.errorMessage, isNull);

    // The served archive is rebuilt on each deploy, so a local file with a
    // different size is still a usable PMTiles archive.
    finalFile().writeAsBytesSync(archive.sublist(0, archive.length - 1));
    final OfflinePackState otherSize = await backend.refresh();
    expect(otherSize.status, OfflinePackStatus.ready);
    expect(otherSize.bytesReceived, archive.length - 1);
  });

  test(
    'a corrupt final is idle and can be replaced by a fresh start',
    () async {
      final _FakePackClient client = _FakePackClient(
        (_) => _response(archive, 200),
      );
      makeBackend(client);
      finalFile().writeAsBytesSync(<int>[1, 2, 3]);
      expect((await backend.refresh()).status, OfflinePackStatus.idle);
      expect(partFile().existsSync(), isFalse);

      final List<OfflinePackState> states = <OfflinePackState>[];
      await backend.start(states.add);

      expect(states.last.status, OfflinePackStatus.ready);
      expect(finalFile().readAsBytesSync(), archive);
      expect(partFile().existsSync(), isFalse);
    },
  );

  test('controller cancels the active stream and keeps progress', () async {
    final StreamController<List<int>> body = StreamController<List<int>>();
    addTearDown(() => unawaited(body.close()));
    final _FakePackClient client = _FakePackClient(
      (_) => http.StreamedResponse(body.stream, 200),
    );
    makeBackend(client);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        offlinePackProvider.overrideWith(
          () => OfflinePackController(backend: backend),
        ),
      ],
    );
    addTearDown(container.dispose);

    final Future<void> running = container
        .read(offlinePackProvider.notifier)
        .start();
    body.add(archive.sublist(0, 5));
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(offlinePackProvider).status,
      OfflinePackStatus.downloading,
    );

    container.read(offlinePackProvider.notifier).cancel();
    await running;
    expect(container.read(offlinePackProvider).status, OfflinePackStatus.idle);
    expect(partFile().readAsBytesSync(), archive.sublist(0, 5));
  });

  test('HTTP 416 restarts from zero and succeeds', () async {
    seedPart(archive.sublist(0, 4));
    final _FakePackClient client = _FakePackClient((http.BaseRequest req) {
      if (req.headers['Range'] == 'bytes=4-') {
        return _response(<int>[], 416);
      }
      return _response(
        archive,
        200,
        headers: <String, String>{'content-length': '${archive.length}'},
      );
    });
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(client.requests.length, 2);
    expect(client.requests.first.headers['Range'], 'bytes=4-');
    expect(client.requests.last.headers['Range'], isNull);
    expect(states.last.status, OfflinePackStatus.ready);
    expect(partFile().existsSync(), isFalse);
  });

  test('a new server archive size is downloaded and promoted', () async {
    // deploy-static rebuilds the archive from the newest Protomaps
    // build, so the served size can differ from the baked estimate.
    final _FakePackClient client = _FakePackClient(
      (_) => _response(
        archive,
        200,
        headers: <String, String>{'content-length': '${archive.length}'},
      ),
    );
    makeBackend(client, expectedBytes: archive.length + 3);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(states.last.status, OfflinePackStatus.ready);
    expect(states.last.totalBytes, archive.length);
    expect(finalFile().readAsBytesSync(), archive);
    expect(partFile().existsSync(), isFalse);
  });

  test('an oversized part recovers through HTTP 416', () async {
    seedPart(List<int>.filled(archive.length + 5, 0));
    final _FakePackClient client = _FakePackClient((http.BaseRequest req) {
      if (req.headers['Range'] != null) return _response(<int>[], 416);
      return _response(
        archive,
        200,
        headers: <String, String>{'content-length': '${archive.length}'},
      );
    });
    makeBackend(client);
    final List<OfflinePackState> states = <OfflinePackState>[];

    await backend.start(states.add);

    expect(
      client.requests.first.headers['Range'],
      'bytes=${archive.length + 5}-',
    );
    expect(client.requests.last.headers['Range'], isNull);
    expect(states.last.status, OfflinePackStatus.ready);
    expect(finalFile().readAsBytesSync(), archive);
    expect(partFile().existsSync(), isFalse);
  });

  test(
    'a part without a validator restarts from zero instead of mixing',
    () async {
      // The host rebuilds the archive between deploys; bytes from the old
      // build must never be appended to the new one.
      partFile().writeAsBytesSync(archive.sublist(0, 4));
      final _FakePackClient client = _FakePackClient((http.BaseRequest req) {
        expect(req.headers['Range'], isNull);
        expect(req.headers['If-Range'], isNull);
        return _response(
          archive,
          200,
          headers: <String, String>{
            'content-length': '${archive.length}',
            'etag': '"v2"',
          },
        );
      });
      makeBackend(client);
      final List<OfflinePackState> states = <OfflinePackState>[];

      await backend.start(states.add);

      expect(states.last.status, OfflinePackStatus.ready);
      expect(finalFile().readAsBytesSync(), archive);
      expect(partMetaFile().existsSync(), isFalse);
    },
  );

  test(
    'web backend and controller report unsupported without storage',
    () async {
      const web.WebOfflinePackBackend stub = web.WebOfflinePackBackend();
      backend = stub;
      final List<OfflinePackState> states = <OfflinePackState>[];

      expect(stub.isSupported, isFalse);
      await stub.start(states.add);
      expect(states.single.status, OfflinePackStatus.unsupported);
      expect((await stub.refresh()).status, OfflinePackStatus.unsupported);
      expect((await stub.delete()).status, OfflinePackStatus.unsupported);

      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          offlinePackProvider.overrideWith(
            () => OfflinePackController(backend: stub),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(
        container.read(offlinePackProvider).status,
        OfflinePackStatus.unsupported,
      );
      await container.read(offlinePackProvider.notifier).start();
      expect(
        container.read(offlinePackProvider).status,
        OfflinePackStatus.unsupported,
      );
    },
  );
}
