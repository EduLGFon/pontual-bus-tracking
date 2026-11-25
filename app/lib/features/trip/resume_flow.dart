// Automatic, visible resume of an interrupted trip. Cold start and app
// resume call [resumeActiveTrip]; it never prompts and never blocks the
// first frame. The active-trip bar and persistent notification are the
// visible result. See ARCHITECTURE.md 8.5 and RF04.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pontual/app/providers.dart';
import 'package:pontual/core/time/clock.dart';
import 'package:pontual/data/prefs/consent_store.dart';
import 'package:pontual/data/prefs/trip_intent_store.dart';
import 'package:pontual/domain/trip/trip_intent.dart';
import 'package:pontual/domain/trip/trip_resume.dart';
import 'package:pontual/domain/trip/trip_state.dart';
import 'package:pontual/features/trip/location_service.dart';
import 'package:pontual/features/trip/permission_sheet.dart';
import 'package:pontual/features/trip/trip_controller.dart';
import 'package:pontual/platform/android/permission_gateway.dart';
import 'package:pontual/ui/shell/trip_host.dart';

/// Process-wide guard so two callers (cold start + resume) never race.
bool _resumeInFlight = false;

/// Attempts to resume a stored trip without prompting. Returns true only
/// when the trip is re-established and attached to [tripHostProvider].
Future<bool> resumeActiveTrip(
  ProviderContainer container, {
  TripIntentStore intents = const TripIntentStore(),
  ConsentStore consentStore = const ConsentStore(),
  PermissionGateway gateway = const GeolocatorPermissionGateway(),
  LocationService Function()? locations,
  Clock? clock,
  Future<int> Function(ProviderContainer container)? consentVersionOf,
}) async {
  if (_resumeInFlight) {
    return false;
  }
  _resumeInFlight = true;
  TripController? controller;
  try {
    final Clock now = clock ?? SystemClock();
    final TripIntent? intent = await intents.read();
    if (intent == null) {
      return false;
    }
    if (!canResumeTrip(intent, now.nowMs())) {
      await intents.clear();
      return false;
    }
    final TripController? live = container.read(tripHostProvider);
    if (live != null && tripInProgress(live.state)) {
      return false;
    }
    final int version = consentVersionOf != null
        ? await consentVersionOf(container)
        : (await (await container.read(
            remoteConfigRepoProvider.future,
          )).current()).consentVersion;
    if (!await consentStore.covers(version)) {
      await intents.clear();
      return false;
    }
    // Never prompt: only resume when the grant is already usable.
    final LocationPermissionState permission = await gateway.check();
    if (permission != LocationPermissionState.granted) {
      return false;
    }
    bool precise = true;
    try {
      precise = await gateway.preciseAccuracy();
    } catch (_) {
      precise = true;
    }
    if (!precise) {
      return false;
    }
    if (!await gateway.servicesOn()) {
      return false;
    }
    controller = TripController(
      TripDeps(
        api: container.read(busApiProvider),
        gateway: gateway,
        consentStore: consentStore,
        consentVersion: version,
        locations: locations ?? LocationService.production,
        clock: now,
        tripIntents: intents,
      ),
    );
    final bool ok = await controller.resumeTrip(intent);
    if (ok) {
      container.read(tripHostProvider.notifier).attach(controller);
      controller = null;
      return true;
    }
    final StartFailure? reason = controller.failReason;
    if (reason == null ||
        reason == StartFailure.declined ||
        reason == StartFailure.outsideArea ||
        reason == StartFailure.failed) {
      await intents.clear();
    }
    controller.dispose();
    controller = null;
    return false;
  } catch (_) {
    controller?.dispose();
    controller = null;
    return false;
  } finally {
    _resumeInFlight = false;
  }
}
