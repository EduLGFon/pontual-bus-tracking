// Trip intent store tests: versioned JSON round trip, corrupt and legacy
// records read as null, and persisted keys stay minimal.
// PRIVACY: only line id, label and timestamps persist; never coordinates.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/data/prefs/trip_intent_store.dart';
import 'package:pontual/domain/trip/trip_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

TripIntent intent({
  int lineId = 42,
  String lineLabel = 'Linha 42',
  int startedAtMs = 1000,
  int lastAliveAtMs = 2000,
}) {
  return TripIntent(
    lineId: lineId,
    lineLabel: lineLabel,
    startedAtMs: startedAtMs,
    lastAliveAtMs: lastAliveAtMs,
  );
}

Future<void> putRaw(String raw) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    tripIntentPrefsKey: raw,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('write then read round trips the intent', () async {
    const TripIntentStore store = TripIntentStore();
    await store.write(intent());
    final TripIntent? read = await store.read();
    expect(read, isNotNull);
    expect(read!.lineId, 42);
    expect(read.lineLabel, 'Linha 42');
    expect(read.startedAtMs, 1000);
    expect(read.lastAliveAtMs, 2000);
  });

  test('persisted JSON has exactly the minimal keys', () async {
    const TripIntentStore store = TripIntentStore();
    await store.write(intent());
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(tripIntentPrefsKey);
    expect(raw, isNotNull);
    final Object? decoded = jsonDecode(raw!);
    expect(decoded, isA<Map<String, dynamic>>());
    final Map<String, dynamic> json = decoded! as Map<String, dynamic>;
    expect(
      json.keys.toSet(),
      equals(<String>{'v', 'line', 'label', 'startedAtMs', 'lastAliveAtMs'}),
    );
    expect(json['v'], 1);
    expect(json['line'], 42);
    expect(json['label'], 'Linha 42');
    expect(json['startedAtMs'], 1000);
    expect(json['lastAliveAtMs'], 2000);
  });

  test('clear removes the stored intent', () async {
    const TripIntentStore store = TripIntentStore();
    await store.write(intent());
    expect(await store.read(), isNotNull);
    await store.clear();
    expect(await store.read(), isNull);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(tripIntentPrefsKey), isFalse);
  });

  test('missing key reads as null', () async {
    expect(await const TripIntentStore().read(), isNull);
  });

  test('corrupt JSON reads as null', () async {
    await putRaw('{not json');
    expect(await const TripIntentStore().read(), isNull);
  });

  test('unknown version reads as null', () async {
    await putRaw(
      '{"v":2,"line":42,"label":"L","startedAtMs":1,"lastAliveAtMs":2}',
    );
    expect(await const TripIntentStore().read(), isNull);
  });

  test('missing version reads as null', () async {
    await putRaw('{"line":42,"label":"L","startedAtMs":1,"lastAliveAtMs":2}');
    expect(await const TripIntentStore().read(), isNull);
  });

  test('wrong types read as null', () async {
    for (final String raw in <String>[
      '[]',
      '"text"',
      '{"v":1,"line":"42","label":"L","startedAtMs":1,"lastAliveAtMs":2}',
      '{"v":1,"line":42,"label":7,"startedAtMs":1,"lastAliveAtMs":2}',
      '{"v":1,"line":42,"label":"L","startedAtMs":"1","lastAliveAtMs":2}',
      '{"v":1,"line":42,"label":"L","startedAtMs":1,"lastAliveAtMs":null}',
    ]) {
      await putRaw(raw);
      expect(await const TripIntentStore().read(), isNull, reason: raw);
    }
  });

  test('line zero or negative reads as null', () async {
    await putRaw(
      '{"v":1,"line":0,"label":"L","startedAtMs":1,"lastAliveAtMs":2}',
    );
    expect(await const TripIntentStore().read(), isNull);
    await putRaw(
      '{"v":1,"line":-3,"label":"L","startedAtMs":1,"lastAliveAtMs":2}',
    );
    expect(await const TripIntentStore().read(), isNull);
  });

  test('negative timestamps read as null', () async {
    await putRaw(
      '{"v":1,"line":42,"label":"L","startedAtMs":-1,"lastAliveAtMs":2}',
    );
    expect(await const TripIntentStore().read(), isNull);
    await putRaw(
      '{"v":1,"line":42,"label":"L","startedAtMs":1,"lastAliveAtMs":-2}',
    );
    expect(await const TripIntentStore().read(), isNull);
  });

  test('non-string stored value reads as null without throwing', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      tripIntentPrefsKey: 123,
    });
    expect(await const TripIntentStore().read(), isNull);
  });

  test('read never throws on arbitrary values', () async {
    for (final String raw in <String>['', '{}', '{"v":1}', 'null', '5']) {
      await putRaw(raw);
      expect(await const TripIntentStore().read(), isNull, reason: raw);
    }
  });
}
