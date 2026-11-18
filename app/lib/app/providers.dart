// Riverpod providers wiring features to data. Side effects live in
// controllers, not widgets. Providers are overridable in tests.
// See ARCHITECTURE.md 14.3.
import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:pontual/core/config/env.dart';
import 'package:pontual/core/errors/failures.dart';
import 'package:pontual/core/geo/geo.dart' as geo;
import 'package:pontual/core/time/clock.dart';
import 'package:pontual/data/api/bus_api.dart';
import 'package:pontual/data/api/dto.dart';
import 'package:pontual/data/config/remote_config.dart';
import 'package:pontual/data/net/http_client.dart';
import 'package:pontual/data/prefs/token_store.dart';
import 'package:pontual/data/realtime/vehicle_repository.dart';
import 'package:pontual/data/learning/learning_repository.dart';
import 'package:pontual/domain/learning/learned_route.dart';
import 'package:pontual/domain/learning/learned_route_index.dart';
import 'package:pontual/domain/learning/learned_stop.dart';
import 'package:pontual/domain/learning/global_stop.dart';
import 'package:pontual/domain/learning/place.dart';
import 'package:pontual/domain/learning/eta_estimate.dart';
import 'package:pontual/data/static_data/static_data.dart';
import 'package:pontual/features/trip/location_service.dart';
import 'package:pontual/ui/models/features.dart';
import 'package:pontual/ui/shell/trip_host.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Shared keep-alive HTTP client for the app lifetime.
final Provider<http.Client> httpClientProvider = Provider<http.Client>((
  Ref ref,
) {
  final http.Client client = createHttpClient();
  ref.onDispose(client.close);
  return client;
});

/// Opaque device token storage.
final Provider<TokenStore> tokenStoreProvider = Provider<TokenStore>((Ref ref) {
  return const TokenStore();
});

/// Theme mode selected in Settings. Defaults to system; loaded from
/// prefs at startup by PontualApp.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  /// Applies the mode chosen in Settings.
  void set(ThemeMode mode) {
    state = mode;
  }
}

/// Provides the current theme mode.
final NotifierProvider<ThemeModeNotifier, ThemeMode> themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

/// Timetable build date (dd/MM/yyyy) from the bundled manifest, shown
/// in Settings after the timetables prefix.
final FutureProvider<String> timetableDateProvider = FutureProvider<String>((
  Ref ref,
) async {
  try {
    final String manifest = await rootBundle.loadString(
      'assets/data/manifest.json',
    );
    final Map<String, dynamic> decoded =
        jsonDecode(manifest) as Map<String, dynamic>;
    final String? generatedAt = decoded['generated_at'] as String?;
    if (generatedAt == null) {
      return '';
    }
    final DateTime dt = DateTime.parse(generatedAt);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year}';
  } catch (_) {
    return '';
  }
});

/// API client. Performs no network calls until used by trip sharing.
final Provider<BusApi> busApiProvider = Provider<BusApi>((Ref ref) {
  final TokenStore store = ref.watch(tokenStoreProvider);
  return BusApi(
    client: ref.watch(httpClientProvider),
    baseUrl: () => apiBaseUrl,
    readToken: store.read,
    writeToken: store.write,
  );
});

/// App-wide feature flags. Compile-time defaults for now; the remote
/// flags path already exists for maintenance and update gates.
final Provider<Features> appFeaturesProvider = Provider<Features>(
  (Ref ref) => const Features(),
);

/// Learning repository for crowd-sourced route/stops/ETA. Performs no
/// network calls until used.
final Provider<LearningRepository> learningRepositoryProvider =
    Provider<LearningRepository>((Ref ref) {
      return LearningRepository(
        client: ref.watch(httpClientProvider),
        baseUrl: () => apiBaseUrl,
      );
    });

/// Static data repository built from bundled assets.
final FutureProvider<StaticDataRepository> staticDataRepoProvider =
    FutureProvider<StaticDataRepository>((Ref ref) async {
      final String manifest = await rootBundle.loadString(
        'assets/data/manifest.json',
      );
      Map<String, dynamic>? decodedManifest;
      try {
        decodedManifest = jsonDecode(manifest) as Map<String, dynamic>;
      } catch (_) {
        decodedManifest = null;
      }
      final String linesName = _linesNameOfManifest(decodedManifest, manifest);
      final String stopsName = _stopsNameOfManifest(decodedManifest);
      final Future<String> linesFuture = rootBundle.loadString(
        'assets/data/$linesName',
      );
      final Future<String> stopsFuture = stopsName.isEmpty
          ? Future<String>.value('[]')
          : rootBundle
                .loadString('assets/data/$stopsName')
                .catchError((Object _) => '[]');
      final Map<String, dynamic>? routes =
          decodedManifest?['routes'] as Map<String, dynamic>?;
      final Future<Map<String, String>> routesFuture;
      if (routes == null || routes.isEmpty) {
        routesFuture = Future<Map<String, String>>.value(<String, String>{});
      } else {
        routesFuture =
            Future.wait(
              routes.entries.map((MapEntry<String, dynamic> e) async {
                try {
                  final String body = await rootBundle.loadString(
                    'assets/data/${e.value}',
                  );
                  return MapEntry<String, String>(e.key, body);
                } catch (_) {
                  // Missing asset: fall back to network later.
                  return null;
                }
              }),
            ).then(
              (List<MapEntry<String, String>?> entries) => <String, String>{
                for (final MapEntry<String, String>? e in entries)
                  if (e != null) e.key: e.value,
              },
            );
      }
      final List<dynamic> loaded = await Future.wait(<Future<dynamic>>[
        linesFuture,
        stopsFuture,
        routesFuture,
      ]);
      return StaticDataRepository(
        client: ref.watch(httpClientProvider),
        staticBaseUrl: () => staticBaseUrl,
        bundleManifestJson: manifest,
        bundleLinesJson: loaded[0] as String,
        bundleStopsJson: loaded[1] as String,
        bundleRoutes: loaded[2] as Map<String, String>,
        prefs: SharedPreferences.getInstance,
        nowMs: () => DateTime.now().millisecondsSinceEpoch,
      );
    });

/// Global learned stops shared by every line. Successful non-empty stops
/// stay cached; an empty result stays auto-disposed so the next line screen
/// retries instead of showing a blank map for the app lifetime.
final allStopsProvider = FutureProvider.autoDispose<List<GlobalStop>>((
  Ref ref,
) async {
  List<GlobalStop> stops = const <GlobalStop>[];
  bool networkStops = false;
  try {
    final LearningRepository repo = ref.watch(learningRepositoryProvider);
    final Result<List<GlobalStop>?> res = await repo.fetchAllStops();
    if (res is Ok<List<GlobalStop>?>) {
      final List<GlobalStop>? fetched = res.value;
      if (fetched != null) {
        stops = fetched
            .where((GlobalStop s) => s.isValid)
            .toList(growable: false);
        networkStops = stops.isNotEmpty;
      }
    }
  } catch (_) {
    // Fall through to the static fallback.
  }
  if (stops.isEmpty) {
    try {
      final StaticDataRepository repo = await ref.watch(
        staticDataRepoProvider.future,
      );
      final List<StopPoint> staticStops = await repo.stops();
      stops = staticStops
          .map(
            (StopPoint s) => GlobalStop(
              id: s.id,
              lat: s.lat,
              lng: s.lng,
              radiusM: 30,
              passes: 0,
              name: s.name,
              lines: const <StopLineRef>[],
            ),
          )
          .where((GlobalStop s) => s.isValid)
          .toList(growable: false);
    } catch (_) {
      stops = const <GlobalStop>[];
    }
  }
  // Only a non-empty network result is a success worth caching. A static
  // fallback after 404 or failure must retry on the next mount. The guard
  // covers the provider being disposed during the async gap.
  if (networkStops && stops.isNotEmpty) {
    try {
      ref.keepAlive();
    } catch (_) {
      // Disposed during the async gap: nothing to keep alive.
    }
  }
  return stops;
});

/// Opaque failure for a stop arrivals request. Carries no coordinates or
/// server details; the sheet only needs to show its generic retry copy.
class StopArrivalsFailure implements Exception {
  /// Creates the failure.
  const StopArrivalsFailure();

  @override
  String toString() => 'StopArrivalsFailure';
}

/// Predicted arrivals for one stop. Null only for a 404. A failed request
/// throws so the sheet can show an honest failure state. No polling.
final stopArrivalsProvider = FutureProvider.autoDispose
    .family<StopArrivals?, String>((Ref ref, String stopId) async {
      final LearningRepository repo = ref.watch(learningRepositoryProvider);
      final Result<StopArrivals?> res = await repo.fetchStopArrivals(stopId);
      if (res is Ok<StopArrivals?>) {
        return res.value;
      }
      throw const StopArrivalsFailure();
    }, retry: (int retryCount, Object error) => null);

/// Learned route polyline for a line id. Returns null when unavailable or
/// not yet promoted; never throws.
/// City public places for place search. Empty on any failure.
final placesProvider = FutureProvider<List<Place>>((Ref ref) async {
  try {
    final String raw = await rootBundle.loadString('assets/data/places.json');
    final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map(
          (dynamic e) => Place.fromJson(
            (e as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  } catch (_) {
    return const <Place>[];
  }
});

/// Learned route polyline for a line id. Null when unavailable.
final learnedRouteProvider = FutureProvider.autoDispose
    .family<LearnedRoute?, int>((Ref ref, int lineId) async {
      try {
        final LearningRepository repo = ref.watch(learningRepositoryProvider);
        final Result<LearnedRoute?> res = await repo.fetchLearnedRoute(lineId);
        if (res is Ok<LearnedRoute?>) {
          return res.value;
        }
        return null;
      } catch (_) {
        return null;
      }
    });

/// Convenience: primary learned polyline only, for callers that expect a
/// single string. Null when unavailable or fallback.
final learnedRoutePolylineProvider = FutureProvider.autoDispose
    .family<String?, int>((Ref ref, int lineId) async {
      final LearnedRoute? r = await ref.watch(
        learnedRouteProvider(lineId).future,
      );
      if (r != null && !r.fallback && r.polyline != null) {
        return r.polyline;
      }
      return null;
    });

/// Learned stops for a line id. Null when unavailable.
final learnedStopsProvider = FutureProvider.autoDispose
    .family<LearnedStopsResult?, int>((Ref ref, int lineId) async {
      try {
        final LearningRepository repo = ref.watch(learningRepositoryProvider);
        final Result<LearnedStopsResult?> res = await repo.fetchStops(lineId);
        if (res is Ok<LearnedStopsResult?>) return res.value;
        return null;
      } catch (_) {
        return null;
      }
    });

/// Bulk learned-routes index for place search. Fetched once per app
/// lifetime; empty on failure.
final learnedRoutesIndexProvider = FutureProvider<LearnedRoutesIndex>((
  Ref ref,
) async {
  try {
    final LearningRepository repo = ref.watch(learningRepositoryProvider);
    final Result<LearnedRoutesIndex> res = await repo.fetchLearnedRoutesIndex();
    if (res is Ok<LearnedRoutesIndex>) return res.value;
    return LearnedRoutesIndex.empty;
  } catch (_) {
    return LearnedRoutesIndex.empty;
  }
});

/// ETA estimate for a line at a stop. Null when unavailable.
final etaProvider = FutureProvider.autoDispose
    .family<EtaResult?, ({int lineId, String stopId})>((
      Ref ref,
      ({int lineId, String stopId}) args,
    ) async {
      try {
        final LearningRepository repo = ref.watch(learningRepositoryProvider);
        final Result<EtaResult?> res = await repo.fetchEta(
          args.lineId,
          args.stopId,
        );
        if (res is Ok<EtaResult?>) return res.value;
        return null;
      } catch (_) {
        return null;
      }
    });

/// Route polyline for a single line code. Empty when the line has no route
/// or the data is unavailable; never throws.
final routeProvider = FutureProvider.autoDispose
    .family<List<latlong2.LatLng>, String>((Ref ref, String code) async {
      try {
        final StaticDataRepository repo = await ref.watch(
          staticDataRepoProvider.future,
        );
        return await repo.route(code);
      } catch (_) {
        return const <latlong2.LatLng>[];
      }
    });

/// Decoded route points for a line id, memoized per line. Prefers the
/// learned polyline when published, else the static route. Decoded once
/// per input change so the 5 s vehicle tick does not re-decode a
/// hundreds-point polyline on the UI thread.
/// Decodes both directions of the route for a line. Returns a record with
/// the go and return point lists. Falls back to the static route for the
/// go direction when no learned route is available.
final decodedRouteProvider = Provider.autoDispose
    .family<
      ({List<latlong2.LatLng> go, List<latlong2.LatLng> back}),
      ({int lineId, String code})
    >((Ref ref, ({int lineId, String code}) args) {
      final LearnedRoute? learned = ref
          .watch(learnedRouteProvider(args.lineId))
          .value;
      List<latlong2.LatLng> decode(String poly) {
        return geo
            .decodePolyline(poly)
            .map((geo.LatLng p) => latlong2.LatLng(p.lat, p.lng))
            .toList(growable: false);
      }

      List<latlong2.LatLng> go = const <latlong2.LatLng>[];
      List<latlong2.LatLng> back = const <latlong2.LatLng>[];
      if (learned != null && !learned.fallback) {
        if (learned.polyline != null) {
          try {
            go = decode(learned.polyline!);
          } catch (_) {
            go = const <latlong2.LatLng>[];
          }
        }
        if (learned.returnPolyline != null) {
          try {
            back = decode(learned.returnPolyline!);
          } catch (_) {
            back = const <latlong2.LatLng>[];
          }
        }
      }
      if (go.isEmpty) {
        go =
            ref.watch(routeProvider(args.code)).value ??
            const <latlong2.LatLng>[];
      }
      return (go: go, back: back);
    });

/// Convenience provider exposing only the return direction points.
final decodedReturnRouteProvider = Provider.autoDispose
    .family<List<latlong2.LatLng>, ({int lineId, String code})>((
      Ref ref,
      ({int lineId, String code}) args,
    ) {
      return ref.watch(decodedRouteProvider(args)).back;
    });

/// Alias for [decodedRouteProvider].
final decodedRoutesProvider = decodedRouteProvider;

/// Lines name from an already-decoded manifest. Parses once per load.
String _linesNameOfManifest(Map<String, dynamic>? decoded, String manifest) {
  final Map<String, dynamic>? doc = decoded ?? _tryDecodeManifest(manifest);
  final String? name = doc?['lines'] as String?;
  if (name != null && name.isNotEmpty) {
    return name;
  }
  return 'lines.json';
}

/// Stops name from an already-decoded manifest.
String _stopsNameOfManifest(Map<String, dynamic>? decoded) {
  final String? name = decoded?['stops'] as String?;
  if (name != null && name.isNotEmpty) {
    return name;
  }
  return '';
}

Map<String, dynamic>? _tryDecodeManifest(String manifest) {
  try {
    return jsonDecode(manifest) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

/// Cached lines shown instantly on first paint.
final FutureProvider<List<StaticLine>> linesProvider =
    FutureProvider<List<StaticLine>>((Ref ref) async {
      final StaticDataRepository repo = await ref.watch(
        staticDataRepoProvider.future,
      );
      return repo.lines();
    });

/// Last good live-lines payload. A failed refresh keeps these dots
/// instead of blanking every live badge on any network blip.
class LastLive extends Notifier<LiveLines> {
  /// Creates the holder with no lines live.
  LastLive() : super();

  @override
  LiveLines build() => const LiveLines(<List<int>>[]);

  /// Remembers [live] as the last good payload.
  void set(LiveLines live) {
    state = live;
  }
}

/// Holds the last good live-lines payload across failed refreshes.
final NotifierProvider<LastLive, LiveLines> lastLiveProvider =
    NotifierProvider<LastLive, LiveLines>(LastLive.new);

/// Minimum gap between /v1/live calls (ARCHITECTURE.md 9.5 S03).
const Duration liveRefreshMinGap = Duration(seconds: 10);

/// Coordinates live-lines refreshes for the open, resumed and
/// pull-to-refresh triggers. There is no polling timer: dots refresh when
/// the user opens the app, returns to it, or pulls the list.
class LiveRefresher {
  /// Creates the refresher bound to [ref].
  LiveRefresher(this._ref);

  final Ref _ref;
  int _lastCallMs = 0;

  /// Records that a fetch started, so the gap also covers the first load.
  void markFetched() {
    _lastCallMs = DateTime.now().millisecondsSinceEpoch;
  }

  /// Fetches /v1/live again unless the last call is younger than
  /// [liveRefreshMinGap]. Waits for the payload so a pull-to-refresh
  /// spinner ends with the new dots; the last good payload survives a
  /// failure.
  Future<void> refresh() async {
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastCallMs < liveRefreshMinGap.inMilliseconds) {
      return;
    }
    try {
      _ref.invalidate(liveProvider);
      await _ref.read(liveProvider.future);
    } on Object {
      // A failed fetch or a disposed container keeps the last good dots.
    }
  }
}

/// App-lifetime live refresher.
final Provider<LiveRefresher> liveRefresherProvider = Provider<LiveRefresher>(
  (Ref ref) => LiveRefresher(ref),
);

/// Live-lines indicator. Loading or error states keep the last good dots
/// rather than spinners or blanking: cached content never waits on the
/// network.
final FutureProvider<LiveLines> liveProvider = FutureProvider<LiveLines>((
  Ref ref,
) async {
  ref.read(liveRefresherProvider).markFetched();
  final BusApi api = ref.watch(busApiProvider);
  final result = await api.getLive();
  if (result is Ok<LiveLines>) {
    ref.read(lastLiveProvider.notifier).set(result.value);
    return result.value;
  }
  return ref.read(lastLiveProvider);
});

/// Anonymous recent arrivals per line (D30). Null while loading or on
/// any failure: history cards hide instead of breaking.
final arrivalsProvider = FutureProvider.autoDispose
    .family<ArrivalsPayload?, int>((Ref ref, int lineId) async {
      final BusApi api = ref.watch(busApiProvider);
      final Result<ArrivalsPayload> result = await api.getArrivals(lineId);
      if (result is Ok<ArrivalsPayload>) {
        return result.value;
      }
      return null;
    });

/// Remote flags repository.
final FutureProvider<RemoteConfigRepository> remoteConfigRepoProvider =
    FutureProvider<RemoteConfigRepository>((Ref ref) async {
      final String bundle = await rootBundle.loadString(
        'assets/data/config.json',
      );
      return RemoteConfigRepository(
        client: ref.watch(httpClientProvider),
        staticBaseUrl: () => staticBaseUrl,
        bundleConfigJson: bundle,
        prefs: SharedPreferences.getInstance,
        nowMs: () => DateTime.now().millisecondsSinceEpoch,
      );
    });

/// Tile URL template from remote flags with an OSM fallback.
final FutureProvider<String> tileUrlProvider = FutureProvider<String>((
  Ref ref,
) async {
  try {
    final RemoteConfigRepository repo = await ref.watch(
      remoteConfigRepoProvider.future,
    );
    return (await repo.current()).tileUrl;
  } catch (_) {
    return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  }
});

/// WebSocket base URL derived from the API base URL.
String wsBaseUrlOf(String api) {
  final Uri uri = Uri.parse(api);
  final String scheme = uri.scheme == 'https' ? 'wss' : 'ws';
  return '$scheme://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
}

/// Vehicle stream per line. Leaving the screen stops the stream and
/// frees the repository.
final vehicleRepoProvider = Provider.autoDispose.family<VehicleRepository, int>(
  (Ref ref, int lineId) {
    final BusApi api = ref.watch(busApiProvider);
    final VehicleRepository repo = VehicleRepository(
      fetchSnapshot: (int id) async {
        final Result<VehiclesSnapshot> res = await api.getVehicles(id);
        if (res is Err<VehiclesSnapshot>) {
          throw StateError('snapshot failed');
        }
        final VehiclesSnapshot snap = (res as Ok<VehiclesSnapshot>).value;
        return ClientSnapshot(
          vehicles: snap.vehicles
              .map(
                (List<num?> row) => ClientVehicle(
                  id: (row[0] as num).toInt(),
                  lat: (row[1] as num).toDouble(),
                  lng: (row[2] as num).toDouble(),
                  heading: row[3]?.toDouble(),
                  kmh: (row[4] as num).toDouble(),
                  members: (row[5] as num).toInt(),
                  ageS: (row[6] as num).toInt(),
                  paceKmh: row.length > 7 ? row[7]?.toDouble() : null,
                ),
              )
              .toList(),
          reports: snap.reports
              .map((ReportDTO r) => ClientReport.fromDto(r))
              .toList(),
        );
      },
      openChannel: (Uri url) {
        final WebSocketChannel channel = WebSocketChannel.connect(url);
        // A failed connect completes `ready` with an error in addition to
        // the stream error the repository already handles. Without this the
        // `ready` future escapes to the zone as an uncaught error on web.
        unawaited(channel.ready.then<void>((_) {}, onError: (_) {}));
        return Future<WebSocketChannel>.value(channel);
      },
      wsBaseUrl: () => wsBaseUrlOf(apiBaseUrl),
      clock: SystemClock(),
      launch: (Future<void> task) {
        unawaited(task);
      },
    );
    ref.onDispose(() {
      unawaited(repo.stop().then((_) => repo.dispose()));
    });
    return repo;
  },
);

/// Read-only access to the active trip's latest accepted in-memory fix, for
/// display reuse only (never persisted, logged, or sent). Returns null when
/// no trip runs or before the first accepted fix. Overridable in tests with
/// a fake fix reader.
final Provider<TripFix? Function()> liveTripFixReaderProvider =
    Provider<TripFix? Function()>((Ref ref) {
      return () => ref.read(tripHostProvider)?.lastFix;
    });
