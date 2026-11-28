import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pontual/core/diagnostics/diagnostics_uploader.dart';
import 'package:pontual/core/logging/log.dart';
import 'package:pontual/data/config/remote_config.dart' show appVersion;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Log.clearForTest();
    Log.resetPrefsProviderForTest();
    DiagnosticsUploader.resetForTest();
  });

  group('DiagnosticsUploader', () {
    test('body carries real metadata, id and crash; no PII fields', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{
            'l': 'w',
            'm': 'msg',
            'c': 'ctx',
            't': 123,
          }),
        ],
        'diag_crash_v1': 'boom',
      });
      Map<String, dynamic>? captured;
      final MockClient client2 = MockClient((http.Request req) async {
        captured = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response('', 204);
      });
      await DiagnosticsUploader(client: client2).uploadIfOptedIn(true);

      expect(captured, isNotNull);
      expect(captured!['build'], appVersion);
      expect((captured!['platform'] as String).length, lessThanOrEqualTo(20));
      expect((captured!['os'] as String).length, lessThanOrEqualTo(60));
      final String id = captured!['id'] as String;
      expect(id.length, 36);
      expect(captured!['crash'], 'boom');
      expect(captured!.containsKey('model'), isFalse);
      // No PII-ish fields.
      for (final String forbidden in <String>[
        'lat',
        'lng',
        'coordinate',
        'token',
        'sessionId',
        'deviceId',
        'userId',
      ]) {
        expect(captured!.containsKey(forbidden), isFalse);
      }
    });

    test('two failed uploads send the same id', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg'}),
        ],
      });
      final List<String> ids = <String>[];
      final MockClient client = MockClient((http.Request req) async {
        ids.add((jsonDecode(req.body) as Map<String, dynamic>)['id'] as String);
        return http.Response('', 500);
      });
      await DiagnosticsUploader(client: client).uploadIfOptedIn(true);
      await DiagnosticsUploader(client: client).uploadIfOptedIn(true);
      expect(ids.length, 2);
      expect(ids[0], ids[1]);
    });

    test('new batch after success sends a different id', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg1'}),
        ],
      });
      final List<String> ids = <String>[];
      final MockClient okClient = MockClient((http.Request req) async {
        ids.add((jsonDecode(req.body) as Map<String, dynamic>)['id'] as String);
        return http.Response('', 204);
      });
      await DiagnosticsUploader(client: okClient).uploadIfOptedIn(true);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg2'}),
        ],
      });
      final MockClient client2 = MockClient((http.Request req) async {
        ids.add((jsonDecode(req.body) as Map<String, dynamic>)['id'] as String);
        return http.Response('', 204);
      });
      await DiagnosticsUploader(client: client2).uploadIfOptedIn(true);

      expect(ids.length, 2);
      expect(ids[0], isNot(ids[1]));
    });

    test('record appended during upload survives success', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'before'}),
        ],
      });
      final Completer<void> gate = Completer<void>();
      final MockClient client = MockClient((http.Request req) async {
        await gate.future;
        return http.Response('', 204);
      });
      final Future<void> upload = DiagnosticsUploader(client: client)
          .uploadIfOptedIn(true);
      // Let the uploader read its snapshot.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      Log.w('during');
      await Log.flushPersistForTest();
      gate.complete();
      await upload;

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> raw = prefs.getStringList('diag_logs_v1')!;
      expect(raw.length, 1);
      expect((jsonDecode(raw.first) as Map<String, dynamic>)['m'], 'during');
    });

    test('crash replaced during upload survives success', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg'}),
        ],
        'diag_crash_v1': 'old',
      });
      final Completer<void> gate = Completer<void>();
      final MockClient client = MockClient((http.Request req) async {
        await gate.future;
        return http.Response('', 204);
      });
      final Future<void> upload = DiagnosticsUploader(client: client)
          .uploadIfOptedIn(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await DiagnosticsUploader.persistCrash('new');
      gate.complete();
      await upload;

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('diag_crash_v1'), 'new');
    });

    test('blank build falls back to unknown', () {
      expect(DiagnosticsUploader.buildValue(''), 'unknown');
      expect(DiagnosticsUploader.buildValue('   '), 'unknown');
      expect(DiagnosticsUploader.buildValue('1.2.3'), '1.2.3');
    });

    test('clears records and crash only on success', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg'}),
        ],
        'diag_crash_v1': 'boom',
      });
      final MockClient failClient = MockClient(
        (_) async => http.Response('', 500),
      );
      await DiagnosticsUploader(client: failClient).uploadIfOptedIn(true);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('diag_logs_v1'), isNotNull);
      expect(prefs.getString('diag_crash_v1'), 'boom');

      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg'}),
        ],
        'diag_crash_v1': 'boom',
      });
      final MockClient okClient = MockClient(
        (_) async => http.Response('', 204),
      );
      await DiagnosticsUploader(client: okClient).uploadIfOptedIn(true);
      final SharedPreferences prefs2 = await SharedPreferences.getInstance();
      expect(prefs2.getStringList('diag_logs_v1'), isNull);
      expect(prefs2.getString('diag_crash_v1'), isNull);
    });

    test('clears records on any 2xx response', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg'}),
        ],
        'diag_crash_v1': 'boom',
        'diag_bundle_id_v1': 'old-id',
      });
      final MockClient okClient = MockClient(
        (_) async => http.Response('', 202),
      );
      await DiagnosticsUploader(client: okClient).uploadIfOptedIn(true);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('diag_logs_v1'), isNull);
      expect(prefs.getString('diag_crash_v1'), isNull);
      expect(prefs.getString('diag_bundle_id_v1'), isNull);
    });

    test('opt-out clears persisted diagnostics locally', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'msg'}),
        ],
        'diag_crash_v1': 'boom',
        'diag_bundle_id_v1': 'bundle',
      });
      var called = false;
      final MockClient client = MockClient((_) async {
        called = true;
        return http.Response('', 204);
      });
      await DiagnosticsUploader(client: client).uploadIfOptedIn(false);
      expect(called, isFalse);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('diag_logs_v1'), isNull);
      expect(prefs.getString('diag_crash_v1'), isNull);
      expect(prefs.getString('diag_bundle_id_v1'), isNull);
    });

    test('crash write failure keeps in-memory crash for upload', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final _FlakyPrefs prefs = _FlakyPrefs(
        await SharedPreferences.getInstance(),
      );
      prefs.failSetString = true;
      DiagnosticsUploader.setPrefsProviderForTest(() async => prefs);
      await DiagnosticsUploader.persistCrash('boom');
      final String? crash = await DiagnosticsUploader.readCrash();
      expect(crash, 'boom');

      prefs.failSetString = false;
      Log.w('trigger');
      await Log.flushPersistForTest();
      Map<String, dynamic>? captured;
      final MockClient client = MockClient((http.Request req) async {
        captured = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response('', 204);
      });
      await DiagnosticsUploader(client: client).uploadIfOptedIn(true);
      expect(captured?['crash'], 'boom');
    });
  });

  group('Log persist', () {
    test('50 rapid warnings persist in order', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      Log.clearForTest();
      for (int i = 0; i < 50; i++) {
        Log.w('w$i');
      }
      await Log.flushPersistForTest();
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> raw = prefs.getStringList('diag_logs_v1')!;
      expect(raw.length, 50);
      for (int i = 0; i < 50; i++) {
        final Map<String, dynamic> r =
            jsonDecode(raw[i]) as Map<String, dynamic>;
        expect(r['m'], 'w$i');
      }
    });

    test('failed write is retried on next persist', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      Log.clearForTest();
      final _FlakyPrefs prefs = _FlakyPrefs(
        await SharedPreferences.getInstance(),
      );
      Log.setPrefsProviderForTest(() async => prefs);

      prefs.failSetStringList = true;
      Log.w('lost?');
      await Log.flushPersistForTest();
      expect(prefs.store['diag_logs_v1'], isNull);

      prefs.failSetStringList = false;
      Log.w('next');
      await Log.flushPersistForTest();
      final List<String> raw = prefs.store['diag_logs_v1']! as List<String>;
      final List<String> messages = raw
          .map(
            (String s) =>
                (jsonDecode(s) as Map<String, dynamic>)['m'] as String,
          )
          .toList();
      expect(messages, contains('lost?'));
      expect(messages, contains('next'));
    });

    test('clearPersisted drops pending records from failed writes', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      Log.clearForTest();
      final _FlakyPrefs prefs = _FlakyPrefs(
        await SharedPreferences.getInstance(),
      );
      Log.setPrefsProviderForTest(() async => prefs);

      prefs.failSetStringList = true;
      Log.w('before-clear');
      await Log.flushPersistForTest();
      expect(prefs.store['diag_logs_v1'], isNull);

      await Log.clearPersisted();
      expect(prefs.store['diag_logs_v1'], isNull);

      prefs.failSetStringList = false;
      Log.w('after-clear');
      await Log.flushPersistForTest();
      final List<String> raw = prefs.store['diag_logs_v1']! as List<String>;
      final List<String> messages = raw
          .map(
            (String s) =>
                (jsonDecode(s) as Map<String, dynamic>)['m'] as String,
          )
          .toList();
      expect(messages, <String>['after-clear']);
    });

    test('clearPersistedUpTo drops pending records', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'uploaded'}),
        ],
      });
      Log.clearForTest();
      final _FlakyPrefs prefs = _FlakyPrefs(
        await SharedPreferences.getInstance(),
      );
      Log.setPrefsProviderForTest(() async => prefs);

      prefs.failSetStringList = true;
      Log.w('pending');
      await Log.flushPersistForTest();

      await Log.clearPersistedUpTo(1);
      expect(prefs.store['diag_logs_v1'], isNull);

      prefs.failSetStringList = false;
      Log.w('kept');
      await Log.flushPersistForTest();
      final List<String> raw = prefs.store['diag_logs_v1']! as List<String>;
      final List<String> messages = raw
          .map(
            (String s) =>
                (jsonDecode(s) as Map<String, dynamic>)['m'] as String,
          )
          .toList();
      expect(messages, <String>['kept']);
    });

    test('readPersisted skips malformed records', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'diag_logs_v1': <String>[
          '{bad json',
          jsonEncode(<String, dynamic>{'l': 'w', 'm': 'ok'}),
        ],
      });
      final List<Map<String, dynamic>> records = await Log.readPersisted();
      expect(records.length, 1);
      expect(records.first['m'], 'ok');
    });

    test('readPersisted returns empty on read failure', () async {
      final _FlakyPrefs prefs = _FlakyPrefs(
        await SharedPreferences.getInstance(),
      );
      prefs.failGetStringList = true;
      Log.setPrefsProviderForTest(() async => prefs);
      final List<Map<String, dynamic>> records = await Log.readPersisted();
      expect(records, isEmpty);
    });
  });

  group('FlutterError handling', () {
    test('stores context and stack truncated to 4000', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final String bigStack = 'S' * 5000;
      final FlutterErrorDetails details = FlutterErrorDetails(
        exception: Exception('boom'),
        stack: StackTrace.fromString(bigStack),
        context: ErrorDescription('building Foo'),
      );
      await DiagnosticsUploader.recordFlutterError(details);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String stored = prefs.getString('diag_crash_v1')!;
      expect(stored.length, lessThanOrEqualTo(4000));
      expect(stored, contains('Exception: boom'));
      expect(stored, contains('building Foo'));
      expect(stored, contains('S'));
    });

    test('buildCrash preserves stack beyond 1000 chars within 4000 limit', () {
      final String stack = 'X' * 2000;
      final FlutterErrorDetails details = FlutterErrorDetails(
        exception: Exception('boom'),
        stack: StackTrace.fromString(stack),
        context: ErrorDescription('ctx'),
      );
      final String crash = DiagnosticsUploader.buildCrash(details);
      expect(crash.length, lessThanOrEqualTo(4000));
      expect(crash, contains('X' * 1500));
    });
  });
}

class _FlakyPrefs extends Fake implements SharedPreferences {
  _FlakyPrefs(this._inner);

  final SharedPreferences _inner;
  bool failSetStringList = false;
  bool failGetStringList = false;
  bool failSetString = false;
  final Map<String, Object?> store = <String, Object?>{};

  @override
  List<String>? getStringList(String key) {
    if (failGetStringList) throw Exception('read failed');
    final Object? value = store[key];
    if (value is List<String>) return value;
    return _inner.getStringList(key);
  }

  @override
  Future<bool> setStringList(String key, List<String> value) async {
    if (failSetStringList) throw Exception('write failed');
    store[key] = value;
    return _inner.setStringList(key, value);
  }

  @override
  String? getString(String key) {
    final Object? value = store[key];
    if (value is String) return value;
    return _inner.getString(key);
  }

  @override
  Future<bool> setString(String key, String value) async {
    if (failSetString) throw Exception('write failed');
    store[key] = value;
    return _inner.setString(key, value);
  }

  @override
  Future<bool> remove(String key) async {
    store.remove(key);
    return _inner.remove(key);
  }
}
