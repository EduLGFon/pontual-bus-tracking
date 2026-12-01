import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pontual/app/providers.dart';
import 'package:pontual/core/time/clock.dart';
import 'package:pontual/data/api/bus_api.dart';
import 'package:pontual/data/prefs/consent_store.dart';
import 'package:pontual/domain/trip/trip_intent.dart';
import 'package:pontual/domain/trip/trip_state.dart';
import 'package:pontual/features/trip/location_service.dart';
import 'package:pontual/features/trip/permission_sheet.dart';
import 'package:pontual/features/trip/resume_flow.dart';
import 'package:pontual/features/trip/trip_controller.dart';
import 'package:pontual/ui/shell/trip_host.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_rig.dart' as rig;

class _CountingGateway extends rig.MutableGateway {
  int requests = 0;

  @override
  Future<LocationPermissionState> request() async {
    requests += 1;
    return super.request();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'consent_version_accepted': 2,
      'consent_version_posted': 2,
    });
    LocationService.resetGateForTest();
    TripController.resetActiveForTest();
  });

  tearDown(() {
    // Process-wide guard may be stuck only on failure; reset for safety.
  });

  test('happy path resumes, attaches, posts resume', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway();
    final rig.FakeTripIntents intents = rig.FakeTripIntents();
    const TripIntent intent = TripIntent(
      lineId: 7,
      lineLabel: 'Linha 7',
      startedAtMs: 400000,
      lastAliveAtMs: 499970,
    );
    intents.current = intent;

    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final LocationService locations = LocationService(
      positionStream: (_) => positions.stream,
      batteryLevel: () async => 80,
      charging: () async => false,
      nowMs: () => clock.nowMs(),
    );

    String? token;
    String? lastStartBody;
    int starts = 0;
    final MockClient client = MockClient((http.Request req) async {
      final String path = req.url.path;
      if (path == '/v1/devices') {
        return http.Response('{"token":"bm1_t","exp":1,"id":"d"}', 201);
      }
      if (path == '/v1/consents') {
        return http.Response('{"ok":true}', 200);
      }
      if (path == '/v1/trip') {
        if (req.method == 'DELETE') {
          return http.Response('', 204);
        }
        starts += 1;
        lastStartBody = req.body;
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        busApiProvider.overrideWithValue(
          BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
        ),
      ],
    );

    final Future<bool> future = resumeActiveTrip(
      container,
      intents: intents,
      consentStore: const ConsentStore(),
      gateway: gateway,
      locations: () => locations,
      clock: clock,
      consentVersionOf: (_) async => 2,
    );
    for (int i = 0; i < 100; i++) {
      positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    final bool ok = await future;
    expect(ok, isTrue);
    expect(container.read(tripHostProvider)!.state, isA<TripActive>());
    expect(starts, 1);
    expect(lastStartBody, contains('"resume":true'));
    expect(container.read(tripHostProvider)!.startedAtMs, 400000);
    expect(gateway.requests, 0);

    final TripController? c = container.read(tripHostProvider);
    c?.dispose();
    await positions.close();
    container.dispose();
  });

  test('stale intent clears store and does not POST', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway();
    final rig.FakeTripIntents intents = rig.FakeTripIntents();
    const TripIntent intent = TripIntent(
      lineId: 7,
      lineLabel: 'Linha 7',
      startedAtMs: 400000,
      lastAliveAtMs: 400000,
    );
    // 11 minutes old.
    final TripIntent stale = TripIntent(
      lineId: intent.lineId,
      lineLabel: intent.lineLabel,
      startedAtMs: intent.startedAtMs,
      lastAliveAtMs: clock.nowMs() - 11 * 60 * 1000,
    );
    intents.current = stale;

    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final LocationService locations = LocationService(
      positionStream: (_) => positions.stream,
      batteryLevel: () async => 80,
      charging: () async => false,
      nowMs: () => clock.nowMs(),
    );

    String? token;
    int starts = 0;
    final MockClient client = MockClient((http.Request req) async {
      if (req.url.path == '/v1/trip' && req.method != 'DELETE') {
        starts += 1;
      }
      return http.Response('{}', 404);
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        busApiProvider.overrideWithValue(
          BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
        ),
      ],
    );

    final bool ok = await resumeActiveTrip(
      container,
      intents: intents,
      consentStore: const ConsentStore(),
      gateway: gateway,
      locations: () => locations,
      clock: clock,
      consentVersionOf: (_) async => 2,
    );
    expect(ok, isFalse);
    expect(intents.current, isNull);
    expect(intents.clears, 1);
    expect(starts, 0);

    await positions.close();
    container.dispose();
  });

  test('consent mismatch clears store and does not start', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway();
    final rig.FakeTripIntents intents = rig.FakeTripIntents();
    const TripIntent intent = TripIntent(
      lineId: 7,
      lineLabel: 'Linha 7',
      startedAtMs: 499000,
      lastAliveAtMs: 499970,
    );
    intents.current = intent;

    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final LocationService locations = LocationService(
      positionStream: (_) => positions.stream,
      batteryLevel: () async => 80,
      charging: () async => false,
      nowMs: () => clock.nowMs(),
    );

    String? token;
    int starts = 0;
    final MockClient client = MockClient((http.Request req) async {
      if (req.url.path == '/v1/trip' && req.method != 'DELETE') {
        starts += 1;
      }
      return http.Response('{}', 404);
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        busApiProvider.overrideWithValue(
          BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
        ),
      ],
    );

    final bool ok = await resumeActiveTrip(
      container,
      intents: intents,
      consentStore: const ConsentStore(),
      gateway: gateway,
      locations: () => locations,
      clock: clock,
      consentVersionOf: (_) async => 999,
    );
    expect(ok, isFalse);
    expect(intents.current, isNull);
    expect(intents.clears, 1);
    expect(starts, 0);

    await positions.close();
    container.dispose();
  });

  test('permission denied keeps intent and does not POST', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway()
      ..permission = LocationPermissionState.denied;
    final rig.FakeTripIntents intents = rig.FakeTripIntents();
    const TripIntent intent = TripIntent(
      lineId: 7,
      lineLabel: 'Linha 7',
      startedAtMs: 499000,
      lastAliveAtMs: 499970,
    );
    intents.current = intent;

    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final LocationService locations = LocationService(
      positionStream: (_) => positions.stream,
      batteryLevel: () async => 80,
      charging: () async => false,
      nowMs: () => clock.nowMs(),
    );

    String? token;
    int starts = 0;
    final MockClient client = MockClient((http.Request req) async {
      if (req.url.path == '/v1/trip' && req.method != 'DELETE') {
        starts += 1;
      }
      if (req.url.path == '/v1/devices') {
        return http.Response('{"token":"bm1_t","exp":1,"id":"d"}', 201);
      }
      if (req.url.path == '/v1/consents') {
        return http.Response('{"ok":true}', 200);
      }
      return http.Response('{}', 404);
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        busApiProvider.overrideWithValue(
          BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
        ),
      ],
    );

    final bool ok = await resumeActiveTrip(
      container,
      intents: intents,
      consentStore: const ConsentStore(),
      gateway: gateway,
      locations: () => locations,
      clock: clock,
      consentVersionOf: (_) async => 2,
    );
    expect(ok, isFalse);
    expect(intents.current, isNotNull);
    expect(intents.clears, 0);
    expect(starts, 0);
    expect(gateway.requests, 0);

    await positions.close();
    container.dispose();
  });

  test('services off keeps intent and does not POST', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway()..services = false;
    final rig.FakeTripIntents intents = rig.FakeTripIntents();
    const TripIntent intent = TripIntent(
      lineId: 7,
      lineLabel: 'Linha 7',
      startedAtMs: 499000,
      lastAliveAtMs: 499970,
    );
    intents.current = intent;

    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final LocationService locations = LocationService(
      positionStream: (_) => positions.stream,
      batteryLevel: () async => 80,
      charging: () async => false,
      nowMs: () => clock.nowMs(),
    );

    String? token;
    int starts = 0;
    final MockClient client = MockClient((http.Request req) async {
      if (req.url.path == '/v1/trip' && req.method != 'DELETE') {
        starts += 1;
      }
      return http.Response('{}', 404);
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        busApiProvider.overrideWithValue(
          BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
        ),
      ],
    );

    final bool ok = await resumeActiveTrip(
      container,
      intents: intents,
      consentStore: const ConsentStore(),
      gateway: gateway,
      locations: () => locations,
      clock: clock,
      consentVersionOf: (_) async => 2,
    );
    expect(ok, isFalse);
    expect(intents.current, isNotNull);
    expect(intents.clears, 0);
    expect(starts, 0);

    await positions.close();
    container.dispose();
  });

  test('live trip guard prevents second resume', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway();
    final rig.FakeTripIntents intents = rig.FakeTripIntents();
    const TripIntent intent = TripIntent(
      lineId: 7,
      lineLabel: 'Linha 7',
      startedAtMs: 499000,
      lastAliveAtMs: 499970,
    );
    intents.current = intent;

    final rig.Rig live = rig.rig(rig.happy());
    await rig.start(live);

    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final LocationService locations = LocationService(
      positionStream: (_) => positions.stream,
      batteryLevel: () async => 80,
      charging: () async => false,
      nowMs: () => clock.nowMs(),
    );

    String? token;
    int starts = 0;
    final MockClient client = MockClient((http.Request req) async {
      if (req.url.path == '/v1/trip' && req.method != 'DELETE') {
        starts += 1;
      }
      if (req.url.path == '/v1/devices') {
        return http.Response('{"token":"bm1_t","exp":1,"id":"d"}', 201);
      }
      if (req.url.path == '/v1/consents') {
        return http.Response('{"ok":true}', 200);
      }
      return http.Response('{}', 404);
    });

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        busApiProvider.overrideWithValue(
          BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
        ),
      ],
    );
    container.read(tripHostProvider.notifier).attach(live.controller);

    final bool ok = await resumeActiveTrip(
      container,
      intents: intents,
      consentStore: const ConsentStore(),
      gateway: gateway,
      locations: () => locations,
      clock: clock,
      consentVersionOf: (_) async => 2,
    );
    expect(ok, isFalse);
    expect(starts, 0);

    live.controller.dispose();
    await live.positions.close();
    await positions.close();
    container.dispose();
  });
}
