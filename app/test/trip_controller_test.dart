// T33 tests: controller solo ride on fakes plus end-card copy.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pontual/core/time/clock.dart';
import 'package:pontual/data/api/bus_api.dart';
import 'package:pontual/data/prefs/consent_store.dart';
import 'package:pontual/domain/trip/auto_end.dart';
import 'package:pontual/domain/trip/trip_intent.dart';
import 'package:pontual/domain/trip/trip_state.dart';
import 'package:pontual/features/trip/location_service.dart';
import 'package:pontual/features/trip/permission_sheet.dart';
import 'package:pontual/features/trip/trip_controller.dart';
import 'package:pontual/platform/android/gnss_quality.dart';
import 'package:pontual/ui/design/theme/theme.dart';
import 'package:pontual/ui/features/trip/trip_end_card.dart';
import 'package:pontual/ui/features/trip/trip_screen.dart';
import 'package:pontual/ui/strings/ui_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_rig.dart' as rig;

class FakeGateway implements PermissionGateway {
  /// Precise-accuracy answer. Flip mid-test for the D71 path.
  bool precise = true;

  @override
  Future<LocationPermissionState> check() async =>
      LocationPermissionState.granted;

  @override
  Future<LocationPermissionState> request() async =>
      LocationPermissionState.granted;

  @override
  Future<bool> servicesOn() async => true;

  @override
  Future<bool> preciseAccuracy() async => precise;

  @override
  Future<void> openSettings() async {}
}

/// Gateway that grants approximate-only location, for the D67 path.
class _ImpreciseGateway extends FakeGateway {
  @override
  Future<bool> preciseAccuracy() async => false;
}

/// Gateway that always denies permission, for the denial path test.
class _DeniedGateway implements PermissionGateway {
  @override
  Future<LocationPermissionState> check() async =>
      LocationPermissionState.denied;

  @override
  Future<LocationPermissionState> request() async =>
      LocationPermissionState.denied;

  @override
  Future<bool> servicesOn() async => true;

  @override
  Future<bool> preciseAccuracy() async => true;

  @override
  Future<void> openSettings() async {}
}

/// Gateway that counts prompts so resume tests prove it never asks.
class _CountingGateway extends rig.MutableGateway {
  /// Non-prompting checks.
  int checks = 0;

  /// OS prompt requests.
  int requests = 0;

  @override
  Future<LocationPermissionState> check() async {
    checks += 1;
    return permission;
  }

  @override
  Future<LocationPermissionState> request() async {
    requests += 1;
    return permission;
  }
}

/// Mock client whose trip start succeeds and whose pings answer with
/// [pingStatus]/[pingBody].
MockClient pingingClient({
  int pingStatus = 200,
  String pingBody = '{"r":"L","n":20}',
}) {
  return MockClient((http.Request req) async {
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
      return http.Response('{"r":"W","n":20}', 201);
    }
    if (path == '/v1/trip/ping') {
      return http.Response(pingBody, pingStatus);
    }
    return http.Response('{}', 404);
  });
}

/// Waits for an observable condition, yielding between attempts.
Future<void> settleUntil(bool Function() done) async {
  for (int i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Flushes pending microtasks and zero-delay callbacks.
Future<void> flushMicrotasks() async {
  for (int i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Records consent version 2 locally so resume starts need no sheet.
Future<void> acceptConsentVersion2() async {
  await const ConsentStore().write(2);
  await const ConsentStore().markPosted(2);
}

Position pos(
  double lat,
  double lng, {
  int timestampMs = 100000,
  double accuracyM = 10,
}) {
  return Position(
    latitude: lat,
    longitude: lng,
    timestamp: DateTime.fromMillisecondsSinceEpoch(timestampMs),
    accuracy: accuracyM,
    altitude: 0,
    heading: 90,
    speed: 8,
    speedAccuracy: 1,
    altitudeAccuracy: 1,
    headingAccuracy: 1,
  );
}

class _ManualTimer implements Timer {
  _ManualTimer(this.dueMs, this._callback);

  int dueMs;
  final void Function() _callback;

  bool _cancelled = false;
  bool _fired = false;

  @override
  int get tick => 0;

  @override
  bool get isActive => !_cancelled && !_fired;

  @override
  void cancel() {
    _cancelled = true;
  }

  void fire() {
    if (_cancelled || _fired) {
      return;
    }
    _fired = true;
    _callback();
  }
}

class _TimerHarness {
  _TimerHarness(this.clock);

  final FakeClock clock;
  final List<_ManualTimer> _timers = <_ManualTimer>[];

  Timer createTimer(Duration duration, void Function() callback) {
    final _ManualTimer t = _ManualTimer(
      clock.nowMs() + duration.inMilliseconds,
      callback,
    );
    _timers.add(t);
    return t;
  }

  void fireDue() {
    bool progress = true;
    while (progress) {
      progress = false;
      final List<_ManualTimer> due = _timers
          .where(
            (_ManualTimer t) =>
                !t._cancelled && !t._fired && t.dueMs <= clock.nowMs(),
          )
          .toList();
      for (final _ManualTimer t in due) {
        t.fire();
        progress = true;
      }
    }
  }
}

TripController controller(
  MockClient client, {
  bool feed = true,
  PermissionGateway? gateway,
  String? initialToken,
}) {
  String? token = initialToken;
  // ignore: close_sinks - single buffered test event; the service owns it.
  final StreamController<Position> positions = StreamController<Position>();
  final TripController controller = TripController(
    TripDeps(
      api: BusApi(
        client: client,
        baseUrl: () => 'http://127.0.0.1:8080',
        readToken: () async => token,
        writeToken: (String t) async => token = t,
      ),
      gateway: gateway ?? FakeGateway(),
      consentStore: const ConsentStore(),
      consentVersion: 2,
      locations: () => LocationService(
        positionStream: (_) => positions.stream,
        batteryLevel: () async => 80,
        charging: () async => false,
        nowMs: () => 100000,
      ),
      clock: FakeClock(100000),
      tripIntents: rig.FakeTripIntents(),
    ),
  );
  if (feed) {
    // Feed one fix on the next microtask so starts observe it.
    scheduleMicrotask(() {
      positions.add(pos(-18.72, -39.85));
    });
  }
  return controller;
}

MockClient happy() {
  return MockClient((http.Request req) async {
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
      return http.Response('{"r":"W","n":20}', 201);
    }
    if (path == '/v1/trip/ping') {
      return http.Response('{"r":"L","n":15}', 200);
    }
    return http.Response('{}', 404);
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    LocationService.resetGateForTest();
    TripController.resetActiveForTest();
  });

  test('solo ride: consent to active to user end', () async {
    final TripController c = controller(happy());
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(started, isTrue);
    for (int i = 0; i < 50 && c.state is! TripActive; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(c.state, isA<TripActive>());
    await c.endTrip();
    expect(c.state, isA<TripIdle>());
    expect(c.endKind, TripEndKind.user);
    c.dispose();
  });

  test('expired token is replaced when the consent request gets 401', () async {
    final List<String?> consentTokens = <String?>[];
    int registrations = 0;
    final MockClient client = MockClient((http.Request req) async {
      switch (req.url.path) {
        case '/v1/devices':
          registrations += 1;
          return http.Response('{"token":"bm1_fresh","exp":1,"id":"d"}', 201);
        case '/v1/consents':
          consentTokens.add(req.headers['authorization']);
          if (req.headers['authorization']!.endsWith('bm1_expired')) {
            return http.Response('{"e":"auth"}', 401);
          }
          return http.Response('{"ok":true}', 200);
        case '/v1/trip':
          if (req.method == 'DELETE') {
            return http.Response('', 204);
          }
          expect(req.headers['authorization']!.endsWith('bm1_fresh'), isTrue);
          return http.Response('{"r":"W","n":20}', 201);
        case '/v1/trip/ping':
          return http.Response('{"r":"L","n":15}', 200);
        default:
          return http.Response('{}', 404);
      }
    });
    final TripController c = controller(client, initialToken: 'bm1_expired');

    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );

    expect(started, isTrue);
    expect(registrations, 1);
    expect(consentTokens, hasLength(2));
    expect(consentTokens.first!.endsWith('bm1_expired'), isTrue);
    expect(consentTokens.last!.endsWith('bm1_fresh'), isTrue);
    c.dispose();
  });

  test('expired token at trip start is renewed and consent reposted', () async {
    await const ConsentStore().write(2);
    await const ConsentStore().markPosted(2);
    int registrations = 0;
    int consentPosts = 0;
    int tripStarts = 0;
    final MockClient client = MockClient((http.Request req) async {
      switch (req.url.path) {
        case '/v1/devices':
          registrations += 1;
          return http.Response('{"token":"bm1_fresh","exp":1,"id":"d"}', 201);
        case '/v1/consents':
          consentPosts += 1;
          expect(req.headers['authorization']!.endsWith('bm1_fresh'), isTrue);
          return http.Response('{"ok":true}', 200);
        case '/v1/trip':
          if (req.method == 'DELETE') {
            return http.Response('', 204);
          }
          tripStarts += 1;
          if (req.headers['authorization']!.endsWith('bm1_expired')) {
            return http.Response('{"e":"auth"}', 401);
          }
          expect(req.headers['authorization']!.endsWith('bm1_fresh'), isTrue);
          return http.Response('{"r":"W","n":20}', 201);
        case '/v1/trip/ping':
          return http.Response('{"r":"L","n":15}', 200);
        default:
          return http.Response('{}', 404);
      }
    });
    final TripController c = controller(client, initialToken: 'bm1_expired');

    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => fail('Already accepted consent must be reused'),
      showPermissions: () async {},
    );

    expect(started, isTrue);
    expect(registrations, 1);
    expect(consentPosts, 1);
    expect(tripStarts, 2);
    c.dispose();
  });

  test('no fix within the timeout reports noGps', () async {
    final TripController c = controller(happy(), feed: false);
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
      firstFixTimeout: const Duration(milliseconds: 50),
    );
    expect(started, isFalse);
    expect(c.failReason, StartFailure.noGps);
    expect(c.state, isA<TripIdle>());
    c.dispose();
  });

  test(
    'start anchors on the first good fix, not the first coarse one',
    () async {
      final FakeClock clock = FakeClock(100000);
      // ignore: close_sinks - closed at the end of the test.
      final StreamController<Position> positions =
          StreamController<Position>.broadcast();
      String? lastStartBody;
      String? token;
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
          lastStartBody = req.body;
          return http.Response('{"r":"W","n":20}', 201);
        }
        if (path == '/v1/trip/ping') {
          return http.Response('{"r":"L","n":15}', 200);
        }
        return http.Response('{}', 404);
      });
      final TripController c = TripController(
        TripDeps(
          api: BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
          gateway: FakeGateway(),
          consentStore: const ConsentStore(),
          consentVersion: 2,
          locations: () => LocationService(
            positionStream: (_) => positions.stream,
            batteryLevel: () async => 80,
            charging: () async => false,
            nowMs: () => clock.nowMs(),
          ),
          clock: clock,
          tripIntents: rig.FakeTripIntents(),
        ),
      );
      bool? started;
      unawaited(
        c
            .startTrip(
              lineId: 7,
              lineLabel: '7',
              showConsent: () async => true,
              showPermissions: () async {},
            )
            .then((bool v) => started = v),
      );
      // Coarse fixes keep the start waiting: nothing is published yet.
      for (int i = 0; i < 20; i++) {
        positions.add(
          pos(-18.70, -39.85, timestampMs: clock.nowMs(), accuracyM: 50),
        );
        await Future<void>.microtask(() {});
      }
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(started, isNull);
      expect(lastStartBody, isNull);
      // The first good fix anchors the trip.
      for (int i = 0; i < 100 && started == null; i++) {
        positions.add(
          pos(-18.72, -39.85, timestampMs: clock.nowMs(), accuracyM: 10),
        );
        await Future<void>.microtask(() {});
      }
      expect(started, isTrue);
      expect(lastStartBody, contains('"lat":-18.72'));
      c.dispose();
      await positions.close();
    },
  );

  test(
    'start falls back to the best-seen fix when no good fix arrives',
    () async {
      final FakeClock clock = FakeClock(100000);
      // ignore: close_sinks - closed at the end of the test.
      final StreamController<Position> positions =
          StreamController<Position>.broadcast();
      String? lastStartBody;
      String? token;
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
          lastStartBody = req.body;
          return http.Response('{"r":"W","n":20}', 201);
        }
        if (path == '/v1/trip/ping') {
          return http.Response('{"r":"L","n":15}', 200);
        }
        return http.Response('{}', 404);
      });
      final TripController c = TripController(
        TripDeps(
          api: BusApi(
            client: client,
            baseUrl: () => 'http://127.0.0.1:8080',
            readToken: () async => token,
            writeToken: (String t) async => token = t,
          ),
          gateway: FakeGateway(),
          consentStore: const ConsentStore(),
          consentVersion: 2,
          locations: () => LocationService(
            positionStream: (_) => positions.stream,
            batteryLevel: () async => 80,
            charging: () async => false,
            nowMs: () => clock.nowMs(),
          ),
          clock: clock,
          tripIntents: rig.FakeTripIntents(),
        ),
      );
      bool? started;
      unawaited(
        c
            .startTrip(
              lineId: 7,
              lineLabel: '7',
              showConsent: () async => true,
              showPermissions: () async {},
              firstFixTimeout: const Duration(milliseconds: 100),
            )
            .then((bool v) => started = v),
      );
      // Only coarse fixes inside the window: the start uses the best one.
      // Keep feeding while waiting: the 100 ms window is real time, and
      // fixes sent before the service subscribes are lost on broadcast.
      // After feeding stops, one last window elapses before the fallback
      // fires, so the test waits past it.
      for (int i = 0; i < 10; i++) {
        positions.add(
          pos(
            i.isEven ? -18.70 : -18.71,
            -39.85,
            timestampMs: clock.nowMs(),
            accuracyM: i.isEven ? 50 : 45,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      for (int i = 0; i < 30 && started == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(started, isTrue);
      expect(lastStartBody, contains('"lat":-18.71'));
      c.dispose();
      await positions.close();
    },
  );

  test(
    'approximate-only grant reports imprecise before any trip call',
    () async {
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
          starts += 1;
          return http.Response('{"r":"W","n":20}', 201);
        }
        return http.Response('{}', 404);
      });
      final TripController c = controller(client, gateway: _ImpreciseGateway());
      final bool started = await c.startTrip(
        lineId: 7,
        lineLabel: '7',
        showConsent: () async => true,
        showPermissions: () async {},
      );
      expect(started, isFalse);
      expect(c.failReason, StartFailure.imprecise);
      expect(c.state, isA<TripIdle>());
      expect(starts, 0);
      c.dispose();
    },
  );

  test('trip records GNSS quality and drops it on stop', () async {
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<GnssQuality> quality =
        StreamController<GnssQuality>();
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    String? token;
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
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => 100000,
        ),
        clock: FakeClock(100000),
        tripIntents: rig.FakeTripIntents(),
        gnssReader: () => quality.stream,
      ),
    );
    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      positions.add(pos(-18.72, -39.85));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    expect(c.lastGnssQuality, isNull);
    quality.add(const GnssQuality(satsUsed: 3, satsView: 9, meanSnrDb: 28));
    for (int i = 0; i < 20 && c.lastGnssQuality == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(c.lastGnssQuality?.satsUsed, 3);
    expect(c.lastGnssQuality?.satsView, 9);
    expect(quality.hasListener, isTrue);
    await c.endTrip();
    expect(c.lastGnssQuality, isNull);
    expect(quality.hasListener, isFalse);
    c.dispose();
    await positions.close();
    await quality.close();
  });

  test('mid-trip approximate downgrade holds sends and resumes', () async {
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final FakeGateway gateway = FakeGateway();
    int pings = 0;
    String? token;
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
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        pings += 1;
        return http.Response('{"r":"W","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: gateway,
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );
    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    Future<void> feed(int n) async {
      // Realistic gaps: back-to-back adds backlog multi-hop stream
      // delivery, and stragglers arrive under later clock readings.
      // Production fixes are seconds apart; 5 ms flushes each fully.
      for (int i = 0; i < n; i++) {
        positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    Future<void> feedOne() async {
      positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    /// Waits until the last ping outcome is applied (slot updated, pump
    /// idle, nothing parked). Polls the observable success clock.
    Future<void> drainAfter(int previousSuccessMs) async {
      for (
        int i = 0;
        i < 50 && (c.lastSuccessMs ?? 0) <= previousSuccessMs;
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    await feed(100);
    for (int i = 0; i < 50 && started == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(started, isTrue);
    expect(c.intervalS, 20);
    // Open the first send slot and prove the healthy path sends.
    clock.advance(21000);
    await feedOne();
    for (int i = 0; i < 50 && pings == 0; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(pings, 1);
    await drainAfter(100000);
    expect(c.intervalS, 15);
    expect(c.isImprecise, isFalse);
    // Three approximate polls flag the trip imprecise.
    gateway.precise = false;
    await c.checkAutoEndForTest();
    await c.checkAutoEndForTest();
    expect(c.isImprecise, isFalse);
    await c.checkAutoEndForTest();
    expect(c.isImprecise, isTrue);
    // Sends hold while imprecise: fixes still record, nothing publishes.
    clock.advance(21000);
    await feed(20);
    for (int i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(pings, 1);
    expect(c.state, isA<TripActive>());
    // Precise returns: the trip resumes without a restart.
    gateway.precise = true;
    await c.checkAutoEndForTest();
    expect(c.isImprecise, isFalse);
    clock.advance(21000);
    await feedOne();
    for (int i = 0; i < 50 && pings == 1; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(pings, 2);
    await drainAfter(121000);
    c.dispose();
    await positions.close();
  });

  test('registration failure reports offline', () async {
    final MockClient client = MockClient((http.Request req) async {
      throw http.ClientException('unreachable');
    });
    final TripController c = controller(client);
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(started, isFalse);
    expect(c.failReason, StartFailure.offline);
    expect(c.state, isA<TripIdle>());
    c.dispose();
  });

  test('registration server error reports failed', () async {
    final MockClient client = MockClient((http.Request req) async {
      if (req.url.path == '/v1/devices') {
        return http.Response('{}', 500);
      }
      return http.Response('{}', 404);
    });
    final TripController c = controller(client);
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(started, isFalse);
    expect(c.failReason, StartFailure.failed);
    expect(c.state, isA<TripIdle>());
    c.dispose();
  });

  test('position stream failure reports service, never silent', () async {
    // Regression: when the native position stream cannot start, the
    // trip must fail visibly instead of showing sharing with no
    // notification and no background fixes.
    String? token;
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: happy(),
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => throw StateError('no stream'),
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => 100000,
        ),
        clock: FakeClock(100000),
        tripIntents: rig.FakeTripIntents(),
      ),
    );
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(started, isFalse);
    expect(c.failReason, StartFailure.service);
    expect(c.state, isA<TripIdle>());
    c.dispose();
  });

  test('mid-trip dead stream ends automatic with service', () async {
    // A dead native stream must never keep showing sharing with no fixes.
    // The controller ends the trip visibly instead.
    final rig.Rig r = rig.rig(rig.happy());
    await rig.start(r);
    r.positions.addError(StateError('OS killed the stream'));
    await Future<void>.delayed(Duration.zero);
    expect(r.locations.hasActiveSubscription, isFalse);
    await r.controller.checkAutoEndForTest();
    expect(r.controller.state, isA<TripIdle>());
    expect(r.controller.endKind, TripEndKind.automatic);
    expect(r.controller.endDetail, 'service');
    // A service failure is recoverable: the persisted intent survives so
    // a restart can offer resume.
    expect(r.intents.current, isNotNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('backgrounded dead stream waits for resume and fails there when the '
      'retry fails', () async {
    // Android denies a foreground-service start from the background, so
    // a dead stream while backgrounded must not end the trip; the one
    // resume retry decides instead.
    late final rig.Rig r;
    bool failRetry = false;
    r = rig.rig(
      rig.happy(),
      positionStream: (_) {
        if (failRetry) {
          return Stream<Position>.error(StateError('service denied'));
        }
        return r.positions.stream;
      },
    );
    await rig.start(r);
    r.positions.addError(StateError('backgrounded OS kill'));
    await Future<void>.delayed(Duration.zero);
    r.background();
    await r.controller.checkAutoEndForTest();
    expect(r.controller.state, isA<TripActive>());
    expect(r.locations.recoveryDeferred, isTrue);
    // The single resume retry fails: the trip ends with service now
    // instead of showing dead sharing.
    failRetry = true;
    r.resume();
    for (int i = 0; i < 100 && r.controller.state is! TripIdle; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(r.controller.state, isA<TripIdle>());
    expect(r.controller.endKind, TripEndKind.automatic);
    expect(r.controller.endDetail, 'service');
    r.controller.dispose();
    await r.positions.close();
  });

  test('startup handshake fails with service when the stream dies', () async {
    // The create POST can outlive the native subscription. A trip must not
    // open sharing on a dead stream that already stopped producing fixes.
    bool postSeen = false;
    final Completer<http.Response> hangingStart = Completer<http.Response>();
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
        postSeen = true;
        return hangingStart.future;
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final rig.Rig r = rig.rig(client);
    bool? started;
    unawaited(
      r.controller
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && !postSeen; i++) {
      r.positions.add(rig.pos(8));
      await Future<void>.microtask(() {});
    }
    expect(postSeen, isTrue);
    // The native stream dies while the create POST is in flight.
    r.positions.addError(StateError('OS kill during start'));
    await Future<void>.delayed(Duration.zero);
    expect(r.locations.hasActiveSubscription, isFalse);
    hangingStart.complete(http.Response('{"r":"W","n":20}', 201));
    for (int i = 0; i < 100 && started == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(started, isFalse);
    expect(r.controller.failReason, StartFailure.service);
    expect(r.controller.state, isA<TripIdle>());
    r.controller.dispose();
    await r.positions.close();
  });

  test('a failed startup handshake persists no intent', () async {
    // The server accepted the start but the device cannot share. A failed
    // start must not auto-resume on the next launch.
    bool postSeen = false;
    final Completer<http.Response> hangingStart = Completer<http.Response>();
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
        postSeen = true;
        return hangingStart.future;
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final rig.Rig r = rig.rig(client);
    bool? started;
    unawaited(
      r.controller
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && !postSeen; i++) {
      r.positions.add(rig.pos(8));
      await Future<void>.microtask(() {});
    }
    expect(postSeen, isTrue);
    r.positions.addError(StateError('OS kill during start'));
    await Future<void>.delayed(Duration.zero);
    hangingStart.complete(http.Response('{"r":"W","n":20}', 201));
    for (int i = 0; i < 100 && started == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(started, isFalse);
    expect(r.controller.failReason, StartFailure.service);
    expect(r.intents.writes, 0);
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('second concurrent trip reports busy', () async {
    // Permanent guard: two controllers must never share the process-wide
    // foreground service. The UI reopens the live trip; this static guard
    // covers any future caller that bypasses the UI.
    final TripController first = controller(happy());
    final bool ok = await first.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(ok, isTrue);
    final TripController second = controller(happy());
    final bool retry = await second.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(retry, isFalse);
    expect(second.failReason, StartFailure.busy);
    await first.endTrip();
    first.dispose();
    second.dispose();
  });

  test('rate-limited start reports busy', () async {
    final MockClient client = MockClient((http.Request req) async {
      final String path = req.url.path;
      if (path == '/v1/devices') {
        return http.Response('{"token":"bm1_t","exp":1,"id":"d"}', 201);
      }
      if (path == '/v1/consents') {
        return http.Response('{"ok":true}', 200);
      }
      if (path == '/v1/trip') {
        return http.Response('{"e":"rate"}', 429);
      }
      return http.Response('{}', 404);
    });
    final TripController c = controller(client);
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(started, isFalse);
    expect(c.failReason, StartFailure.busy);
    c.dispose();
  });

  test('consent rejection clears the posted flag for a repost', () async {
    final MockClient client = MockClient((http.Request req) async {
      final String path = req.url.path;
      if (path == '/v1/devices') {
        return http.Response('{"token":"bm1_t","exp":1,"id":"d"}', 201);
      }
      if (path == '/v1/consents') {
        return http.Response('{"ok":true}', 200);
      }
      if (path == '/v1/trip') {
        return http.Response('{"e":"consent"}', 403);
      }
      return http.Response('{}', 404);
    });
    final TripController c = controller(client);
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(started, isFalse);
    expect(c.failReason, StartFailure.failed);
    expect(await const ConsentStore().readPosted(), isNull);
    c.dispose();
  });

  test('denied permission reports permission', () async {
    final TripController c = controller(happy(), gateway: _DeniedGateway());
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => true,
      showPermissions: () async {},
    );
    expect(started, isFalse);
    expect(c.failReason, StartFailure.permission);
    c.dispose();
  });

  test('declined consent never touches the network', () async {
    int calls = 0;
    final MockClient client = MockClient((_) async {
      calls += 1;
      return http.Response('', 500);
    });
    final TripController c = controller(client);
    final bool started = await c.startTrip(
      lineId: 7,
      lineLabel: '7',
      showConsent: () async => false,
      showPermissions: () async {},
    );
    expect(started, isFalse);
    expect(calls, 0);
    expect(c.state, isA<TripIdle>());
    c.dispose();
  });

  testWidgets('trip screen shows sharing state', (WidgetTester tester) async {
    final TripController c = controller(happy());
    // Kick off without awaiting: each async hop needs pump rounds to flush
    // the fix stream the start is waiting for.
    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: TripScreen(controller: c)),
      ),
    );
    for (int i = 0; i < 30 && started == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(started, isTrue);
    expect(find.textContaining('Compartilhando'), findsWidgets);
    await c.endTrip();
    await tester.pump(const Duration(milliseconds: 100));
    c.dispose();
  });

  test('pings are paced to the server interval', () async {
    String? token;
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    int pings = 0;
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
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        pings += 1;
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );
    Future<void> flush() async {
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      positions.add(pos(-18.72, -39.85));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    // Start (n:20) arms the next slot 20 s out: an immediate fix is
    // tracked for health but sends nothing.
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 0);
    // At the slot the latest fix goes out exactly once.
    clock.advance(20000);
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 1);
    // The ping answer (n:15) re-arms the slot; early fixes wait.
    clock.advance(14000);
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 1);
    clock.advance(1000);
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 2);
    c.dispose();
    await positions.close();
  });

  test('the next ping slot starts at send time, not response time', () async {
    // Regression: re-arming from the response added the round trip to
    // every interval. With the 5 s role cadence a slow response would
    // skip the next fix and halve the effective rate. ARCHITECTURE.md 8.7 says
    // n seconds after the last send.
    String? token;
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    int pings = 0;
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
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        pings += 1;
        // A slow response must not move the next slot.
        clock.advance(3000);
        return http.Response('{"r":"L","n":10}', 200);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );
    Future<void> flush() async {
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      positions.add(pos(-18.72, -39.85));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    // Drain any fix still queued from the start loop at the old clock;
    // it is tracked but pacing-skipped.
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 0);
    // First ping exactly at the 20 s start slot.
    clock.advance(20000);
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 1);
    // The response landed 3 s later, but the next slot is send + 10 s.
    clock.advance(7000);
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 2);
    c.dispose();
    await positions.close();
  });

  test('forcePingNow sends immediately past the pacing slot', () async {
    String? token;
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    int pings = 0;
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
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        pings += 1;
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );
    Future<void> flush() async {
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      positions.add(pos(-18.72, -39.85));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    // Start (n:20) arms the next slot 20 s out: nothing sent yet. One more
    // fix flows through the run loop (tracked for health, pacing-skipped)
    // so there is a latest fix to force out.
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    expect(pings, 0);
    // The test button bypasses the slot and sends the latest fix at once.
    expect(c.forcePingNow(), isTrue);
    await flush();
    expect(pings, 1);
    c.dispose();
    await positions.close();
  });

  test('forcePingNow is false with no trip running', () async {
    final TripController c = controller(happy(), feed: false);
    expect(c.forcePingNow(), isFalse);
    c.dispose();
  });

  test('late outcome from a previous trip is ignored', () async {
    final Completer<http.Response> hanging = Completer<http.Response>();
    String? token;
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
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
        // The first trip sends immediately (n:0) so its ping hangs in
        // flight; the second trip is paced (n:3600) so it sends nothing
        // and only the stale outcome arrives. That isolates the
        // generation guard: any end must come from the stale outcome.
        return http.Response(
          starts == 1 ? '{"r":"W","n":0}' : '{"r":"W","n":3600}',
          201,
        );
      }
      if (path == '/v1/trip/ping') {
        return hanging.future;
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );
    Future<bool> begin() async {
      bool? started;
      unawaited(
        c
            .startTrip(
              lineId: 7,
              lineLabel: '7',
              showConsent: () async => true,
              showPermissions: () async {},
            )
            .then((bool v) => started = v),
      );
      for (int i = 0; i < 100 && started == null; i++) {
        positions.add(pos(-18.72, -39.85));
        await Future<void>.microtask(() {});
      }
      expect(started, isTrue);
      return true;
    }

    await begin();
    // First trip sends one ping and stalls in flight (n:0 slots every
    // fix immediately, so no clock advance is needed).
    positions.add(pos(-18.72, -39.85));
    for (int i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    await c.endTrip();
    expect(c.state, isA<TripIdle>());
    // Second trip on the same controller, then the stale first-trip
    // outcome (even an abuse end) must not touch it.
    await begin();
    hanging.complete(http.Response('{"r":"W","n":20,"e":"abuse"}', 200));
    for (int i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(c.state, isA<TripActive>());
    expect(c.endKind, isNull);
    c.dispose();
    await positions.close();
  });

  test('a spurious gone revives the trip once', () async {
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    int starts = 0;
    int pings = 0;
    bool deadOnce = true;
    String? lastStartBody;
    String? token;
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
        pings += 1;
        if (deadOnce) {
          deadOnce = false;
          return http.Response('{"e":"gone"}', 404);
        }
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );
    Future<void> flush() async {
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    expect(starts, 1);
    // First ping slot 404s: the trip revives instead of ending.
    clock.advance(20000);
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    await flush();
    for (int i = 0; i < 100 && starts < 2; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(starts, 2);
    expect(lastStartBody, contains('"resume":true'));
    expect(pings, 1);
    expect(c.state, isA<TripActive>());
    expect(c.endKind, isNull);
    c.dispose();
    await positions.close();
  });

  test('a persistent gone keeps reviving the trip', () async {
    final FakeClock clock = FakeClock(100000);
    int starts = 0;
    String? lastStartBody;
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
        return http.Response('{"e":"gone"}', 404);
      }
      return http.Response('{}', 404);
    });
    final rig.Rig r = rig.rig(client, clock: clock);
    await rig.start(r);
    expect(starts, 1);
    // Every `gone` revives after the previous success reset the budget;
    // a one-shot rule would have ended the trip on the second 404.
    for (int cycle = 0; cycle < 3; cycle++) {
      clock.advance(20000);
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await settleUntil(() => starts == 2 + cycle);
      expect(r.controller.state, isA<TripActive>());
      expect(r.controller.endKind, isNull);
    }
    expect(starts, 4);
    expect(lastStartBody, contains('"resume":true'));
    expect(r.intents.current, isNotNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('cancel during the create POST ends the orphan record', () async {
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    final Completer<http.Response> hangingStart = Completer<http.Response>();
    bool postSeen = false;
    int deletes = 0;
    String? token;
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
          deletes += 1;
          return http.Response('', 204);
        }
        postSeen = true;
        return hangingStart.future;
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"r":"L","n":15}', 200);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );

    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    // Feed fixes until the create POST is in flight, then cancel under it.
    for (int i = 0; i < 100 && !postSeen; i++) {
      positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    expect(postSeen, isTrue);
    c.cancelStart();
    hangingStart.complete(http.Response('{"r":"W","n":20}', 201));
    for (int i = 0; i < 100 && started == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    // No zombie trip: the start reports cancelled and the orphan server
    // record is ended best-effort instead of lingering unpublished.
    expect(started, isFalse);
    expect(c.failReason, StartFailure.declined);
    expect(c.state, isA<TripIdle>());
    expect(deletes, 1);
    c.dispose();
    await positions.close();
  });

  test('a dead token ends the trip instead of hanging offline', () async {
    final FakeClock clock = FakeClock(100000);
    // ignore: close_sinks - closed at the end of the test.
    final StreamController<Position> positions =
        StreamController<Position>.broadcast();
    String? token;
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
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"e":"auth"}', 401);
      }
      return http.Response('{}', 404);
    });
    final TripController c = TripController(
      TripDeps(
        api: BusApi(
          client: client,
          baseUrl: () => 'http://127.0.0.1:8080',
          readToken: () async => token,
          writeToken: (String t) async => token = t,
        ),
        gateway: FakeGateway(),
        consentStore: const ConsentStore(),
        consentVersion: 2,
        locations: () => LocationService(
          positionStream: (_) => positions.stream,
          batteryLevel: () async => 80,
          charging: () async => false,
          nowMs: () => clock.nowMs(),
        ),
        clock: clock,
        tripIntents: rig.FakeTripIntents(),
      ),
    );

    bool? started;
    unawaited(
      c
          .startTrip(
            lineId: 7,
            lineLabel: '7',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    // The 401 refreshes once, retries, and still 401s: the trip ends
    // instead of retrying with backoff forever.
    clock.advance(20000);
    positions.add(pos(-18.72, -39.85, timestampMs: clock.nowMs()));
    for (int i = 0; i < 100 && c.endKind == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(c.state, isA<TripIdle>());
    expect(c.endKind, TripEndKind.server);
    c.dispose();
    await positions.close();
  });

  test('confirming after dispose does not throw', () {
    final TripController c = controller(happy(), feed: false);
    c.dispose();
    c.confirmStillRiding();
  });

  test(
    'implausible fix is never sent and keeps the last good baseline',
    () async {
      final FakeClock clock = FakeClock(100000);
      final List<String> pingBodies = <String>[];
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
          return http.Response('{"r":"W","n":20}', 201);
        }
        if (path == '/v1/trip/ping') {
          pingBodies.add(req.body);
          return http.Response('{"r":"L","n":15}', 200);
        }
        return http.Response('{}', 404);
      });
      final rig.Rig r = rig.rig(client, clock: clock);
      Future<void> settleUntil(bool Function() done) async {
        for (int i = 0; i < 100 && !done(); i++) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      await rig.start(r);
      // The start fix seeds the send-time baseline. Open the pacing slot
      // and send one good fix so the test can tell a later bad fix from a
      // sent one.
      clock.advance(21000);
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await settleUntil(() => pingBodies.isNotEmpty);
      expect(pingBodies, hasLength(1));
      expect(pingBodies.single, contains('"lat":-18.72'));

      // 250 m north in 5 s is implausible (server teleport rule). It must
      // not be queued, sent, or replace the last good fix.
      clock.advance(5000);
      r.positions.add(
        Position(
          latitude: -18.71775,
          longitude: -39.85,
          timestamp: DateTime.fromMillisecondsSinceEpoch(clock.nowMs()),
          accuracy: 55,
          altitude: 0,
          heading: 90,
          speed: 8,
          speedAccuracy: 1,
          altitudeAccuracy: 1,
          headingAccuracy: 1,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(pingBodies, hasLength(1));
      expect(
        pingBodies.any((String body) => body.contains('-18.71775')),
        isFalse,
      );
      expect(r.controller.lastFix?.lat, -18.72);
      expect(r.controller.lastAccuracyM, 10);
      expect(r.controller.lastBatteryPct, 80);

      // A rejected fix must not replace the supervisor-facing battery or
      // charging values either.
      r.controller.onFixForTest(
        TripFix(
          seq: 99,
          lat: -18.60,
          lng: -39.85,
          speedMps: 8,
          heading: null,
          accuracyM: 55,
          batteryPct: 20,
          charging: true,
          acceptedAtMs: clock.nowMs(),
        ),
      );
      expect(r.controller.lastFix?.lat, -18.72);
      expect(r.controller.lastBatteryPct, 80);
      expect(r.controller.lastCharging, isFalse);

      // The next plausible fix still sends and the trip stays active.
      clock.advance(21000);
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await settleUntil(() => pingBodies.length == 2);
      expect(pingBodies, hasLength(2));
      expect(r.controller.state, isA<TripActive>());
      expect(r.controller.lastFix?.lat, -18.72);
      r.controller.dispose();
      await r.positions.close();
    },
  );

  test(
    'accepted fixes inside one slot cannot accumulate into a server teleport',
    () async {
      final FakeClock clock = FakeClock(100000);
      final _TimerHarness harness = _TimerHarness(clock);
      final List<String> pingBodies = <String>[];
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
          return http.Response('{"r":"W","n":5}', 201);
        }
        if (path == '/v1/trip/ping') {
          pingBodies.add(req.body);
          return http.Response('{"r":"L","n":5}', 200);
        }
        return http.Response('{}', 404);
      });
      final rig.Rig r = rig.rig(
        client,
        clock: clock,
        createTimer: harness.createTimer,
      );
      Future<void> flush() async {
        for (int i = 0; i < 50; i++) {
          await Future<void>.microtask(() {});
          await Future<void>.delayed(Duration.zero);
        }
      }

      await rig.start(r);
      // Send one good fix and let its outcome advance the server baseline.
      clock.advance(5000);
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await flush();
      expect(pingBodies, hasLength(1));

      // Two accepted moves inside the same 5 s send slot. Each is about
      // 175 m from the previous accepted fix, so neither is a wild fix,
      // but together they are about 350 m from the last sent fix.
      clock.advance(2000);
      r.positions.add(
        Position(
          latitude: -18.718426,
          longitude: -39.85,
          timestamp: DateTime.fromMillisecondsSinceEpoch(clock.nowMs()),
          accuracy: 10,
          altitude: 0,
          heading: 90,
          speed: 8,
          speedAccuracy: 1,
          altitudeAccuracy: 1,
          headingAccuracy: 1,
        ),
      );
      await flush();
      expect(pingBodies, hasLength(1));
      clock.advance(2000);
      r.positions.add(
        Position(
          latitude: -18.716853,
          longitude: -39.85,
          timestamp: DateTime.fromMillisecondsSinceEpoch(clock.nowMs()),
          accuracy: 10,
          altitude: 0,
          heading: 90,
          speed: 8,
          speedAccuracy: 1,
          altitudeAccuracy: 1,
          headingAccuracy: 1,
        ),
      );
      await flush();
      expect(pingBodies, hasLength(1));

      // The slot opens. The pending fix is >200 m from the last sent fix
      // at >30 m/s, so it must be dropped rather than sent.
      clock.advance(1000);
      harness.fireDue();
      await flush();
      expect(pingBodies, hasLength(1));
      expect(r.controller.state, isA<TripActive>());

      // A later slot carries a plausible fix normally.
      clock.advance(7000);
      r.positions.add(
        Position(
          latitude: -18.71680,
          longitude: -39.85,
          timestamp: DateTime.fromMillisecondsSinceEpoch(clock.nowMs()),
          accuracy: 10,
          altitude: 0,
          heading: 90,
          speed: 8,
          speedAccuracy: 1,
          altitudeAccuracy: 1,
          headingAccuracy: 1,
        ),
      );
      await flush();
      expect(pingBodies, hasLength(2));
      expect(r.controller.state, isA<TripActive>());
      r.controller.dispose();
      await r.positions.close();
    },
  );

  test('start persists the trip intent', () async {
    final FakeClock clock = FakeClock(100000);
    final rig.Rig r = rig.rig(rig.happy(), clock: clock);
    await rig.start(r);
    final TripIntent? stored = r.intents.current;
    expect(stored, isNotNull);
    expect(stored!.lineId, 7);
    expect(stored.lineLabel, '7');
    expect(stored.startedAtMs, 100000);
    expect(stored.lastAliveAtMs, 100000);
    expect(r.intents.writes, 1);
    r.controller.dispose();
    await r.positions.close();
  });

  test('an intent write failure never fails the trip', () async {
    final rig.Rig r = rig.rig(
      rig.happy(),
      tripIntents: rig.FakeTripIntents(throwOnWrite: true),
    );
    await rig.start(r);
    expect(r.intents.writes, 1);
    expect(r.intents.current, isNull);
    expect(r.controller.state, isA<TripActive>());
    await r.controller.endTrip();
    r.controller.dispose();
    await r.positions.close();
  });

  test('successful pings refresh lastAlive at most every 30 s', () async {
    final FakeClock clock = FakeClock(100000);
    int pings = 0;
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
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        pings += 1;
        return http.Response('{"r":"L","n":20}', 200);
      }
      return http.Response('{}', 404);
    });
    final rig.Rig r = rig.rig(client, clock: clock);
    await rig.start(r);
    expect(r.intents.current?.lastAliveAtMs, 100000);
    // The first success lands inside the 30 s throttle: memory only.
    clock.advance(20000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => pings == 1);
    await flushMicrotasks();
    expect(r.intents.current?.lastAliveAtMs, 100000);
    // The second success is past the throttle: the record is refreshed
    // while the original start time stays untouched.
    clock.advance(30000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => pings == 2);
    await settleUntil(() => r.intents.current?.lastAliveAtMs == 150000);
    expect(r.intents.current?.lastAliveAtMs, 150000);
    expect(r.intents.current?.startedAtMs, 100000);
    r.controller.dispose();
    await r.positions.close();
  });

  test('endTrip clears the stored intent', () async {
    final rig.Rig r = rig.rig(rig.happy());
    await rig.start(r);
    expect(r.intents.current, isNotNull);
    await r.controller.endTrip();
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('dispose does not clear the stored intent', () async {
    final rig.Rig r = rig.rig(rig.happy());
    await rig.start(r);
    final TripIntent? before = r.intents.current;
    expect(before, isNotNull);
    r.controller.dispose();
    await flushMicrotasks();
    // A process teardown keeps the resume hint; only an explicit end clears.
    expect(r.intents.current, same(before));
    await r.positions.close();
  });

  test('a delayed intent write cannot resurrect a cleared intent', () async {
    final FakeClock clock = FakeClock(100000);
    final rig.Rig r = rig.rig(rig.happy(), clock: clock);
    await rig.start(r);
    final Completer<void> gate = Completer<void>();
    r.intents.writeGate = gate;
    clock.advance(30000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => r.intents.writes == 2);
    // The write is parked inside the store; endTrip's clear queues behind
    // it and must still win after the old write finally lands.
    final Future<void> ending = r.controller.endTrip();
    await flushMicrotasks();
    expect(r.intents.current, isNotNull);
    gate.complete();
    await ending;
    expect(r.intents.current, isNull);
    // A new trip writes its own intent afterwards; the old write cannot
    // land again and overwrite it.
    r.intents.writeGate = null;
    bool? started;
    unawaited(
      r.controller
          .startTrip(
            lineId: 9,
            lineLabel: '9',
            showConsent: () async => true,
            showPermissions: () async {},
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    expect(r.intents.current?.lineId, 9);
    expect(r.intents.current?.startedAtMs, 130000);
    r.controller.dispose();
    await r.positions.close();
  });

  test('an automatic end clears the stored intent', () async {
    final FakeClock clock = FakeClock(100000);
    final rig.Rig r = rig.rig(
      pingingClient(pingBody: '{"r":"W","n":20,"e":"idle"}'),
      clock: clock,
    );
    await rig.start(r);
    expect(r.intents.current, isNotNull);
    clock.advance(20000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => r.controller.endKind != null);
    expect(r.controller.endKind, TripEndKind.automatic);
    expect(r.controller.endDetail, 'idle');
    await settleUntil(() => r.intents.current == null);
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('a server end clears the stored intent', () async {
    final FakeClock clock = FakeClock(100000);
    final rig.Rig r = rig.rig(
      pingingClient(pingStatus: 401, pingBody: '{"e":"auth"}'),
      clock: clock,
    );
    await rig.start(r);
    expect(r.intents.current, isNotNull);
    clock.advance(20000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => r.controller.endKind != null);
    expect(r.controller.endKind, TripEndKind.server);
    await settleUntil(() => r.intents.current == null);
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('a transient revive failure keeps the trip and backs off', () async {
    final FakeClock clock = FakeClock(100000);
    int starts = 0;
    int pings = 0;
    bool reviveFails = true;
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
        if (starts > 1 && reviveFails) {
          // A server-side capacity throttle, not a dead record.
          return http.Response('{"e":"capacity"}', 503);
        }
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        pings += 1;
        return http.Response('{"e":"gone"}', 404);
      }
      return http.Response('{}', 404);
    });
    final rig.Rig r = rig.rig(client, clock: clock);
    await rig.start(r);
    expect(starts, 1);
    clock.advance(20000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => starts == 2);
    await settleUntil(() => r.controller.isOffline);
    // The failed revive did not end the trip or drop the intent.
    expect(r.controller.state, isA<TripActive>());
    expect(r.controller.endKind, isNull);
    expect(r.intents.current, isNotNull);
    // Inside the 5 s backoff a new `gone` changes nothing.
    clock.advance(1000);
    expect(r.controller.forcePingNow(), isTrue);
    await settleUntil(() => pings == 2);
    await flushMicrotasks();
    expect(starts, 2);
    expect(r.controller.state, isA<TripActive>());
    expect(r.controller.endKind, isNull);
    // Past the backoff the next revive succeeds and sharing continues.
    reviveFails = false;
    clock.advance(5000);
    expect(r.controller.forcePingNow(), isTrue);
    await settleUntil(() => starts == 3);
    expect(r.controller.state, isA<TripActive>());
    expect(r.controller.endKind, isNull);
    expect(r.controller.isOffline, isFalse);
    expect(r.intents.current, isNotNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('a user end during an in-flight revive cleans up the orphan', () async {
    final FakeClock clock = FakeClock(100000);
    int starts = 0;
    int deletes = 0;
    final Completer<http.Response> reviveStart = Completer<http.Response>();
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
          deletes += 1;
          return http.Response('', 204);
        }
        starts += 1;
        if (starts > 1) {
          return reviveStart.future;
        }
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"e":"gone"}', 404);
      }
      return http.Response('{}', 404);
    });
    final rig.Rig r = rig.rig(client, clock: clock);
    await rig.start(r);
    expect(starts, 1);
    clock.advance(20000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => starts == 2);
    // The rider ends the trip while the resume POST is still in flight.
    await r.controller.endTrip();
    expect(r.controller.state, isA<TripIdle>());
    expect(r.controller.endKind, TripEndKind.user);
    expect(deletes, 1);
    // The late revive must not resurrect or adopt the trip; its orphaned
    // server record is closed instead.
    reviveStart.complete(http.Response('{"r":"W","n":20}', 201));
    await settleUntil(() => deletes == 2);
    expect(deletes, 2);
    expect(r.controller.state, isA<TripIdle>());
    expect(r.controller.endKind, TripEndKind.user);
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('a bodyless 5xx revive failure keeps the trip and retries', () async {
    final FakeClock clock = FakeClock(100000);
    int starts = 0;
    bool reviveFails = true;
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
        if (starts > 1 && reviveFails) {
          // A proxy or restart without a JSON error body: BusApi maps it
          // to ServerFailure('unknown'), which stays transient.
          return http.Response('', 500);
        }
        return http.Response('{"r":"W","n":20}', 201);
      }
      if (path == '/v1/trip/ping') {
        return http.Response('{"e":"gone"}', 404);
      }
      return http.Response('{}', 404);
    });
    final rig.Rig r = rig.rig(client, clock: clock);
    await rig.start(r);
    expect(starts, 1);
    clock.advance(20000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => starts == 2);
    await settleUntil(() => r.controller.isOffline);
    // The bodyless 500 must not end a live trip or drop its intent.
    expect(r.controller.state, isA<TripActive>());
    expect(r.controller.endKind, isNull);
    expect(r.intents.current, isNotNull);
    // Past the 5 s backoff the retry succeeds and sharing continues.
    reviveFails = false;
    clock.advance(5000);
    expect(r.controller.forcePingNow(), isTrue);
    await settleUntil(() => starts == 3);
    expect(r.controller.state, isA<TripActive>());
    expect(r.controller.endKind, isNull);
    expect(r.controller.isOffline, isFalse);
    expect(r.intents.current, isNotNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('a gone past the 4 h cap ends as max without reviving', () async {
    final FakeClock clock = FakeClock(100000);
    final rig.Rig r = rig.rig(
      pingingClient(pingStatus: 404, pingBody: '{"e":"gone"}'),
      clock: clock,
    );
    await rig.start(r);
    clock.advance(tripMaxMs + 1000);
    r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
    await settleUntil(() => r.controller.endKind != null);
    expect(r.controller.state, isA<TripIdle>());
    expect(r.controller.endKind, TripEndKind.automatic);
    expect(r.controller.endDetail, 'max');
    await settleUntil(() => r.intents.current == null);
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('resumeTrip restarts without prompting and keeps the start', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway();
    int starts = 0;
    String? lastStartBody;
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
        return http.Response('{"r":"L","n":20}', 200);
      }
      return http.Response('{}', 404);
    });
    await acceptConsentVersion2();
    final rig.Rig r = rig.rig(client, clock: clock, gateway: gateway);
    const TripIntent intent = TripIntent(
      lineId: 9,
      lineLabel: 'Linha 9',
      startedAtMs: 400000,
      lastAliveAtMs: 450000,
    );
    bool? resumed;
    unawaited(r.controller.resumeTrip(intent).then((bool v) => resumed = v));
    for (int i = 0; i < 100 && resumed == null; i++) {
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    expect(resumed, isTrue);
    expect(gateway.checks, 1);
    expect(gateway.requests, 0);
    expect(starts, 1);
    expect(lastStartBody, contains('"resume":true'));
    expect(lastStartBody, contains('"line":9'));
    expect(r.controller.startedAtMs, 400000);
    expect(r.intents.current?.startedAtMs, 400000);
    expect(r.intents.current?.lastAliveAtMs, 500000);
    r.controller.dispose();
    await r.positions.close();
  });

  test('a resume start skips the consent and permission sheets', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway();
    await acceptConsentVersion2();
    final rig.Rig r = rig.rig(rig.happy(), clock: clock, gateway: gateway);
    bool? started;
    unawaited(
      r.controller
          .startTrip(
            lineId: 9,
            lineLabel: '9',
            resumedStartedAtMs: 400000,
            resume: true,
            showConsent: () async => fail('resume must not show consent'),
            showPermissions: () async =>
                fail('resume must not prompt permission'),
          )
          .then((bool v) => started = v),
    );
    for (int i = 0; i < 100 && started == null; i++) {
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    expect(started, isTrue);
    expect(gateway.checks, 1);
    expect(gateway.requests, 0);
    expect(r.controller.startedAtMs, 400000);
    r.controller.dispose();
    await r.positions.close();
  });

  test('resume permission denial fails without prompting', () async {
    final FakeClock clock = FakeClock(500000);
    final _CountingGateway gateway = _CountingGateway()
      ..permission = LocationPermissionState.denied;
    await acceptConsentVersion2();
    final rig.Rig r = rig.rig(rig.happy(), clock: clock, gateway: gateway);
    final bool started = await r.controller.resumeTrip(
      const TripIntent(
        lineId: 9,
        lineLabel: '9',
        startedAtMs: 400000,
        lastAliveAtMs: 450000,
      ),
      firstFixTimeout: const Duration(milliseconds: 50),
    );
    expect(started, isFalse);
    expect(r.controller.failReason, StartFailure.permission);
    expect(r.controller.state, isA<TripIdle>());
    expect(gateway.checks, 1);
    expect(gateway.requests, 0);
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  test('resume near the 4 h cap ends as max', () async {
    final FakeClock clock = FakeClock(20000000);
    await acceptConsentVersion2();
    final rig.Rig r = rig.rig(rig.happy(), clock: clock);
    final int startedAtMs = clock.nowMs() - tripMaxMs + 10000;
    final TripIntent intent = TripIntent(
      lineId: 7,
      lineLabel: '7',
      startedAtMs: startedAtMs,
      lastAliveAtMs: clock.nowMs() - 1000,
    );
    bool? resumed;
    unawaited(r.controller.resumeTrip(intent).then((bool v) => resumed = v));
    for (int i = 0; i < 100 && resumed == null; i++) {
      r.positions.add(rig.pos(8, timestampMs: clock.nowMs()));
      await Future<void>.microtask(() {});
    }
    expect(resumed, isTrue);
    expect(r.controller.startedAtMs, startedAtMs);
    clock.advance(11000);
    await r.controller.checkAutoEndForTest();
    expect(r.controller.state, isA<TripIdle>());
    expect(r.controller.endKind, TripEndKind.automatic);
    expect(r.controller.endDetail, 'max');
    await settleUntil(() => r.intents.current == null);
    expect(r.intents.current, isNull);
    r.controller.dispose();
    await r.positions.close();
  });

  testWidgets('end cards carry each reason', (WidgetTester tester) async {
    Future<void> pumpCard(TripEndKind kind, String? detail) {
      return tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: pontualLightTheme(),
            home: Scaffold(
              body: TripEndCard(kind: kind, detail: detail),
            ),
          ),
        ),
      );
    }

    await pumpCard(TripEndKind.automatic, 'idle');
    expect(find.textContaining('parado por 10 minutos'), findsOneWidget);

    await pumpCard(TripEndKind.automatic, 'timeout');
    expect(find.textContaining('sem sinal por muito tempo'), findsOneWidget);

    await pumpCard(TripEndKind.abuse, null);
    expect(find.textContaining('inconsistentes'), findsOneWidget);

    await pumpCard(TripEndKind.user, null);
    expect(find.text(UiStrings.endDone), findsOneWidget);
    // Unmount to cancel the auto-dismiss timer before teardown.
    await tester.pumpWidget(Container());
  });
}
