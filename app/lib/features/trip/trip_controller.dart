// TripController: the only place that starts or stops the foreground
// service and sends pings. Orchestrates consent, permission,
// registration, start, fixes, ping outcomes, auto-end, and manual end.
// Widgets read state and call methods; they hold no logic.
// See ARCHITECTURE.md 8.5, 14.3, and S08.
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:pontual/core/errors/failures.dart';
import 'package:pontual/core/logging/log.dart';
import 'package:pontual/core/time/clock.dart';
import 'package:pontual/data/api/bus_api.dart';
import 'package:pontual/data/api/dto.dart';
import 'package:pontual/data/prefs/consent_store.dart';
import 'package:pontual/data/prefs/trip_intent_store.dart';
import 'package:pontual/domain/trip/auto_end.dart';
import 'package:pontual/domain/trip/sampling_policy.dart';
import 'package:pontual/domain/trip/share_phases.dart';
import 'package:pontual/domain/trip/sharing_health.dart';
import 'package:pontual/domain/trip/trip_intent.dart';
import 'package:pontual/domain/trip/trip_state.dart';
import 'package:pontual/features/trip/consent_flow.dart';
import 'package:pontual/features/trip/location_service.dart';
import 'package:pontual/features/trip/permission_sheet.dart';
import 'package:pontual/features/trip/ping_client.dart';
import 'package:pontual/features/trip/trip_supervisor.dart';
import 'package:pontual/platform/android/gnss_quality.dart';

/// Why the last [TripController.startTrip] returned false. Null when the
/// last start succeeded or none ran. Read by the share flow to explain
/// the failure instead of failing silently.
enum StartFailure {
  /// User declined or dismissed the consent sheet. Stays silent.
  declined,

  /// OS permission denied; the flow shows the permission sheets.
  permission,

  /// Granted but approximate-only; the flow asks for Precise instead
  /// of stalling at "waiting for GPS". See D67.
  imprecise,

  /// Network or registration failure.
  offline,

  /// No location fix within the wait window.
  noGps,

  /// Server rate, quota, capacity, or maintenance limits.
  busy,

  /// Fix outside the served area.
  outsideArea,

  /// Foreground service or position stream failed to start. The trip
  /// must fail visibly instead of showing sharing with no notification
  /// and no background fixes.
  service,

  /// Anything else, including consent mismatches after reposting.
  failed,
}

/// Preferred first-fix accuracy in meters for a trip start. The start
/// waits for a fix this good inside the GPS window when one arrives and
/// falls back to the best-seen accepted fix, so a lone coarse fix never
/// anchors the vehicle when a good one follows seconds later. Well
/// under the 60 m publish gate: this never drops a fix. See D65.
const double firstFixGoodAccuracyM = 30;

/// Server trip timeout fallback in milliseconds. ARCHITECTURE.md RF04 and the
/// server default are 10 minutes. The client never uses this to end a
/// trip; it only recognizes that a long web hide probably outlived the
/// server record, so the first `gone` after returning is shown as a
/// timeout instead of silently reviving with a stale fix.
const int webTripTimeoutFallbackMs = 10 * 60 * 1000;

/// Trip end reasons shown on the S09 end card.
enum TripEndKind {
  /// User tapped Desci.
  user,

  /// Idle, timeout, or max duration.
  automatic,

  /// Permission revoked or GPS off.
  permission,

  /// Server abuse decision.
  abuse,

  /// Maintenance or auth failure.
  server,
}

/// Dependencies of the controller. All injected for tests.
class TripDeps {
  /// Creates controller dependencies.
  const TripDeps({
    required this.api,
    required this.gateway,
    required this.consentStore,
    required this.consentVersion,
    required this.locations,
    required this.clock,
    this.tripIntents = const TripIntentStore(),
    this.gnssReader,
    this.createTimer = Timer.new,
  });

  /// Typed API client.
  final BusApi api;

  /// OS permission gateway.
  final PermissionGateway gateway;

  /// Local consent versioning.
  final ConsentStore consentStore;

  /// Current consent text version.
  final int consentVersion;

  /// Location service factory.
  final LocationService Function() locations;

  /// Clock for durations.
  final Clock clock;

  /// Minimal on-device record of an unfinished sharing session. The real
  /// store persists to SharedPreferences so a process restart can offer
  /// resume; tests inject an in-memory fake.
  final TripIntentStore tripIntents;

  /// GNSS quality reader. Null production default uses the real native
  /// channel on Android and an empty stream elsewhere. Tests inject a
  /// fake so no platform channel is ever touched. See D69.
  final GnssQualityReader? gnssReader;

  /// Factory for one-shot timers used by the send scheduler.
  final Timer Function(Duration, void Function()) createTimer;
}

/// Controls one trip from consent to end states.
class TripController extends ChangeNotifier {
  /// Creates a controller. Starts in [TripIdle].
  TripController(this._deps) : _state = const TripIdle();

  /// Process-wide live trip. The foreground service is process-wide, so
  /// two concurrent controllers would race one subscription against the
  /// other's teardown. The UI guard reopens the live trip; this static
  /// guard is defense in depth for any future caller that bypasses it.
  static TripController? _active;

  /// Clears the process-wide live trip. Test-only: isolates suites that
  /// share one isolate across many controllers.
  @visibleForTesting
  static void resetActiveForTest() {
    _active = null;
  }

  final TripDeps _deps;

  /// Current machine state.
  TripState get state => _state;
  TripState _state;

  /// Line being shared, if any.
  int? get lineId => _lineId;
  int? _lineId;

  /// Human line label for the notification.
  String get lineLabel => _lineLabel;
  String _lineLabel = '';

  /// How the last trip ended, for the S09 card.
  TripEndKind? get endKind => _endKind;
  TripEndKind? _endKind;

  /// Human end reason for automatic ends.
  String? get endDetail => _endDetail;
  String? _endDetail;

  /// Trip start time in ms for the elapsed ticker.
  int? get startedAtMs => _startedAtMs;
  int? _startedAtMs;

  /// When the persisted intent was last written, in ms. Pings refresh the
  /// on-device record at most every 30 s to bound prefs writes.
  int _lastIntentWriteMs = 0;

  /// Last time the app saw the trip alive, in ms. Updated on every
  /// successful ping even when the disk write is throttled.
  int _lastAliveAtMs = 0;

  /// Serialized intent storage chain. Every write and clear is appended so
  /// a slow write can never land after a later clear; each task carries the
  /// trip generation captured at enqueue time and skips when it is stale.
  Future<void> _intentWrites = Future<void>.value();

  /// Why the last [startTrip] returned false. Null after a successful
  /// start. The share flow maps this to a user-facing message.
  StartFailure? get failReason => _failReason;
  StartFailure? _failReason;

  /// Server error code of the last failed start, if any (for example
  /// quota, maint, area, register). Shown in the progress details only,
  /// never with coordinates or tokens.
  String? get lastErrorCode => _lastErrorCode;
  String? _lastErrorCode;

  LocationService? _locations;
  StreamSubscription<TripFix>? _fixSub;
  PingClient? _ping;
  Timer? _autoEndTimer;
  Timer? _sendTimer;
  String? _activeToken;
  TripSupervisor? _supervisor;
  SamplingMode _samplingMode = SamplingMode.waiting;
  bool _checking = false;

  /// When the last ping request left the client, in ms. The next slot
  /// is measured from here, not from the response, so a slow round trip
  /// cannot stretch the server interval into a longer effective cadence.
  /// See ARCHITECTURE.md 8.7.
  int _lastPingSentAtMs = 0;

  /// Latest accepted fix that has not yet been sent. Latest-wins: a new
  /// fix replaces the pending one. The scheduler sends it on the next slot.
  TripFix? _pendingFix;

  /// Accepted-at time of the last fix that was actually sent, so a stale
  /// pending fix is never re-sent.
  int _lastSentAcceptedAtMs = 0;

  /// Last send start in ms. The next slot is this plus intervalS*1000.
  int _lastSendStartMs = 0;

  /// True after [cancelStart]. Checked between start steps so the
  /// progress sheet Cancelar button stops the flow promptly.
  bool _cancelled = false;

  /// Requests cancellation of an in-flight [startTrip]. Stops local
  /// resources; the awaiting start observes the closed stream and
  /// returns false with [StartFailure.declined].
  void cancelStart() {
    _cancelled = true;
    _stopLocal();
  }

  /// True while the web page is hidden (foreground-only sharing).
  /// Fixes are dropped while hidden; the server timeout ends the trip
  /// if the page stays hidden. See ARCHITECTURE.md 8.12.
  bool get isWebHidden => _webHidden;
  bool _webHidden = false;

  /// Marks the web page hidden or visible. Notifies listeners so the
  /// banner updates. No-op on repeated values, but a visible transition
  /// still records [hiddenForMs] and may flag a likely server timeout.
  void setWebHidden(bool hidden, {int? hiddenForMs}) {
    if (_disposed) {
      return;
    }
    if (hidden) {
      _webHiddenSinceMs ??= _deps.clock.nowMs();
      if (_webHidden) {
        return;
      }
      _webHidden = true;
      notifyListeners();
      return;
    }
    final int? since = _webHiddenSinceMs;
    final int hiddenMs =
        hiddenForMs ?? (since == null ? 0 : _deps.clock.nowMs() - since);
    _webHiddenSinceMs = null;
    if (tripInProgress(_state) && hiddenMs >= webTripTimeoutFallbackMs) {
      _webTimeoutLikely = true;
    }
    if (!_webHidden) {
      return;
    }
    _webHidden = false;
    notifyListeners();
  }

  /// Web gap recovery after the page becomes visible again. Clears the
  /// pause, then asks the location service for one fresh fix and a stream
  /// restart when it is dead or silent. The accepted fix flows through
  /// the normal paced ping path, so the server interval still wins.
  Future<void> recoverWebSharing({required int hiddenForMs}) async {
    if (_disposed) {
      return;
    }
    setWebHidden(false, hiddenForMs: hiddenForMs);
    if (!tripInProgress(_state)) {
      return;
    }
    await _locations?.recoverNow();
  }

  int? _webHiddenSinceMs;

  /// Handles the app returning to the foreground. Android denies a
  /// foreground-service start from the background, so the one allowed
  /// stream recovery runs now; a failed retry then ends the trip in the
  /// supervision round with detail `service` instead of showing dead
  /// sharing. Ignored while no trip is active or after dispose.
  void _onLifecycleChanged(bool resumed) {
    if (!resumed || _disposed || !tripInProgress(_state)) {
      return;
    }
    unawaited(_resumeAfterBackground());
  }

  Future<void> _resumeAfterBackground() async {
    final LocationService? locations = _locations;
    final String? token = _activeToken;
    if (locations == null || token == null) {
      return;
    }
    await locations.resumeRecovery();
    if (_disposed || !tripInProgress(_state)) {
      return;
    }
    await _checkAutoEnd(token);
  }

  /// Set when the page returns after a hide long enough to outlive the
  /// server timeout. Consumed by the next ping outcome: success clears it,
  /// `gone` is shown as a timeout instead of reviving.
  bool _webTimeoutLikely = false;

  /// True while the RF16 walking prompt should be on screen.
  bool get walkingPromptVisible => _supervisor?.promptVisible ?? false;

  /// True while sends keep failing and only probes go out.
  bool get isOffline => activeRole(_state) == TripRole.offlineSaver;

  /// Current sampling role, null before the trip is active. Read-only;
  /// drives the send cadence copy in the metrics panel.
  TripRole? get role => activeRole(_state);

  /// Last server-instructed send interval in seconds, null before the
  /// first start instruction. Read-only: the server always wins.
  int? get intervalS => _intervalS;
  int? _intervalS;

  /// True while location services are off (stream paused, banner shown).
  bool get isPaused => _supervisor?.paused ?? false;

  /// True while the grant is approximate-only (Precise guidance shown,
  /// sends held). Read-only view of the supervisor flag. See D71.
  bool get isImprecise => _supervisor?.imprecise ?? false;

  /// Last successful ping in ms, null before the first success.
  /// Read-only view of the supervisor clock; never changes behavior.
  int? get lastSuccessMs => _supervisor?.lastSuccessMs;

  /// Last accepted fix accuracy in meters, null before the first fix.
  /// Read-only; recorded on the existing fix path.
  double? get lastAccuracyM => _lastAccuracyM;
  double? _lastAccuracyM;

  /// Last accepted fix battery bucket, null before the first fix.
  /// Read-only; recorded on the existing fix path.
  int? get lastBatteryPct => _lastBatteryPct;
  int? _lastBatteryPct;

  /// Last accepted fix charging flag. Read-only.
  bool get lastCharging => _lastCharging;
  bool _lastCharging = false;

  /// Last GNSS quality sample, null before the first one or off-trip.
  /// Read-only; drives the satellite subtitle on the trip screen.
  /// Signal quality only, never location. See D69.
  GnssQuality? get lastGnssQuality => _lastGnssQuality;
  GnssQuality? _lastGnssQuality;
  StreamSubscription<GnssQuality>? _gnssSub;

  /// Last accepted fix, kept to re-create the server trip if its record
  /// vanishes mid-trip. Memory only, like the accuracy above.
  TripFix? _lastFix;

  /// Last fix the server acknowledged with a successful ping, or the trip
  /// start fix (already sent by the create POST). The send-time teleport
  /// gate compares against this so the client tracks the server baseline,
  /// not every accepted stream fix.
  TripFix? _lastSentFix;

  /// Read-only view of the latest accepted in-memory fix. For display reuse
  /// only (e.g. the line screen viewer dot); never persisted, logged, or
  /// sent by this path. Null off-trip or before the first accepted fix.
  TripFix? get lastFix => _lastFix;

  /// Consecutive transient revive failures. Drives the revive backoff so
  /// a flaky network cannot turn a healthy trip into a dead one.
  int _reviveAttempts = 0;

  /// The trip stays active but does not retry the revive before this
  /// moment, in ms. Zero means a revive may run immediately.
  int _reviveNotBeforeMs = 0;

  /// True while a revive POST is in flight. Late duplicates of the
  /// outcome that triggered it are dropped, not finished.
  bool _reviving = false;

  /// True after the permission is revoked mid-trip (3 bad polls).
  /// Read-only view of the supervisor flag.
  bool get permissionRevoked => _supervisor?.permissionRevoked ?? false;

  /// False while OS location services are off. Read-only.
  bool get servicesOn => !isPaused;

  /// Groups the existing state into signals for the health model.
  /// Read-only; never changes behavior.
  SharingSignals sharingSignals(int nowMs) {
    final bool starting = _state is! TripActive && _state is! TripIdle;
    final bool ended = _state is TripIdle && _endKind != null;
    return SharingSignals(
      ended: ended,
      isStarting: starting,
      offline: isOffline,
      servicesOn: servicesOn,
      permissionGranted: !permissionRevoked,
      imprecise: isImprecise,
      nowMs: nowMs,
      accuracyM: _lastAccuracyM,
      lastSuccessMs: _supervisor?.lastSuccessMs,
      startedAtMs: _startedAtMs,
      batteryPct: _lastBatteryPct,
      charging: _lastCharging,
    );
  }

  /// Resolves the health model for [nowMs]. The result is memoized on
  /// identical inputs so ticker rebuilds do no extra work.
  SharingHealth sharingHealth(int nowMs) {
    final SharingSignals s = sharingSignals(nowMs);
    final SharingHealth? cached = _cachedHealth;
    if (cached != null &&
        _cachedSignals != null &&
        _sameSignals(_cachedSignals!, s)) {
      return cached;
    }
    final SharingHealth h = resolveSharingHealth(s);
    _cachedSignals = s;
    _cachedHealth = h;
    return h;
  }

  SharingSignals? _cachedSignals;
  SharingHealth? _cachedHealth;

  /// Compares two signal sets field by field.
  bool _sameSignals(SharingSignals a, SharingSignals b) {
    return a.ended == b.ended &&
        a.isStarting == b.isStarting &&
        a.offline == b.offline &&
        a.servicesOn == b.servicesOn &&
        a.permissionGranted == b.permissionGranted &&
        a.imprecise == b.imprecise &&
        a.accuracyM == b.accuracyM &&
        a.lastSuccessMs == b.lastSuccessMs &&
        a.startedAtMs == b.startedAtMs &&
        a.nowMs == b.nowMs &&
        a.batteryPct == b.batteryPct &&
        a.charging == b.charging;
  }

  /// Current sampling mode for tests and the location service.
  @visibleForTesting
  SamplingMode get samplingMode => _samplingMode;

  void _set(TripState next) {
    if (_disposed) {
      return;
    }
    _state = next;
    notifyListeners();
  }

  /// Maps an API failure to the share-flow reason shown to the user.
  StartFailure _classify(AppFailure failure) {
    if (failure is NetworkFailure) {
      return StartFailure.offline;
    }
    if (failure is ServerFailure) {
      switch (failure.code) {
        case 'rate':
        case 'quota':
        case 'capacity':
        case 'maint':
          return StartFailure.busy;
        case 'area':
          return StartFailure.outsideArea;
      }
    }
    return StartFailure.failed;
  }

  /// Extracts a short error code for the progress details. Never carries
  /// coordinates, tokens, or messages with values.
  String _codeOf(AppFailure failure) {
    if (failure is NetworkFailure) {
      return 'offline';
    }
    if (failure is ServerFailure) {
      return failure.code;
    }
    return 'failed';
  }

  Future<Result<String>> _registerAndRecordConsent() async {
    final Result<String> registration = await _deps.api.ensureRegistered(
      force: true,
    );
    if (registration is Err<String>) {
      return registration;
    }
    final String token = (registration as Ok<String>).value;
    final Result<bool> posted = await _deps.api.postConsents(
      token,
      _deps.consentVersion,
    );
    if (posted is Err<bool>) {
      return Err<String>(posted.failure);
    }
    await _deps.consentStore.markPosted(_deps.consentVersion);
    return Ok<String>(token);
  }

  /// Persists the minimal trip intent for an interrupted-process resume.
  /// Best effort: storage errors never fail a trip. The disk write is
  /// throttled to one per 30 s unless [force] is set, while the in-memory
  /// last-alive time still advances on every call. The write is queued
  /// behind any earlier intent task and skipped when the trip generation
  /// it was enqueued for is gone.
  Future<void> _persistIntent({
    required int nowMs,
    required int lastAliveAtMs,
    bool force = false,
  }) {
    _lastAliveAtMs = lastAliveAtMs;
    final int? lineId = _lineId;
    final int? startedAtMs = _startedAtMs;
    if (lineId == null || startedAtMs == null) {
      return Future<void>.value();
    }
    if (!force && nowMs - _lastIntentWriteMs < 30000) {
      return Future<void>.value();
    }
    _lastIntentWriteMs = nowMs;
    final int gen = _tripGen;
    final int aliveAtMs = _lastAliveAtMs;
    return _enqueueIntentWrite(() async {
      if (_disposed || gen != _tripGen) {
        return;
      }
      try {
        await _deps.tripIntents.write(
          TripIntent(
            lineId: lineId,
            lineLabel: _lineLabel,
            startedAtMs: startedAtMs,
            lastAliveAtMs: aliveAtMs,
          ),
        );
      } catch (_) {
        // Best effort: losing the resume hint must never fail a trip.
      }
    });
  }

  /// Forgets the persisted intent. Queued behind earlier intent tasks and
  /// skipped when the trip generation it was enqueued for is gone, so a
  /// late clear can never wipe a newer trip's intent. Best effort: a
  /// storage error never fails a trip end.
  Future<void> _clearIntent() {
    _lastIntentWriteMs = 0;
    _lastAliveAtMs = 0;
    final int gen = _tripGen;
    return _enqueueIntentWrite(() async {
      if (_disposed || gen != _tripGen) {
        return;
      }
      try {
        await _deps.tripIntents.clear();
      } catch (_) {
        // Best effort: a failed clear must never fail a trip.
      }
    });
  }

  /// Appends one intent storage task to the serialized chain. The chain
  /// continues even when a task fails; callers still see the task's error.
  Future<void> _enqueueIntentWrite(Future<void> Function() task) {
    final Future<void> next = _intentWrites.then((_) => task());
    _intentWrites = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// Starts a trip on [lineId]. Returns false when consent is declined.
  /// [firstFixTimeout] bounds the wait for the first accepted GPS fix;
  /// expiry sets [failReason] to [StartFailure.noGps]. [onPhase] reports
  /// phase transitions for the progress sheet; it never throws.
  /// With [resume] the rider already granted permission before the
  /// interruption: the flow checks instead of prompting and posts the
  /// server start as a resume. [resumedStartedAtMs] keeps the original
  /// start so elapsed time and the 4 h cap cover the whole trip.
  Future<bool> startTrip({
    required int lineId,
    required String lineLabel,
    required Future<bool> Function() showConsent,
    required Future<void> Function() showPermissions,
    Duration firstFixTimeout = const Duration(seconds: 60),
    bool resume = false,
    int? resumedStartedAtMs,
    void Function(
      SharePhase phase,
      SharePhaseStatus status, {
      String? errorCode,
    })?
    onPhase,
  }) async {
    if (_state is! TripIdle) {
      // A start is already in flight or active (double-tap, retry
      // racing the sheet). Fresh attempts start from Idle only.
      _failReason = StartFailure.busy;
      return false;
    }
    final TripController? live = _active;
    if (live != null && live != this && tripInProgress(live.state)) {
      // Another controller owns the process-wide foreground service.
      // Reopen it instead of racing its teardown.
      _failReason = StartFailure.busy;
      return false;
    }
    _lineId = lineId;
    _lineLabel = lineLabel;
    _endKind = null;
    _endDetail = null;
    _failReason = null;
    _lastErrorCode = null;
    _cancelled = false;
    if (!resume) {
      // A fresh trip owns the intent slot: drop any interrupted record.
      await _clearIntent();
    }
    _sendTimer?.cancel();
    _sendTimer = null;
    _pendingFix = null;
    _lastSentAcceptedAtMs = 0;
    _lastSendStartMs = 0;
    _lastAccuracyM = null;
    _lastBatteryPct = null;
    _lastCharging = false;
    _lastFix = null;
    _lastSentFix = null;
    _intervalS = null;
    _reviveAttempts = 0;
    _reviveNotBeforeMs = 0;
    _reviving = false;
    _webHidden = false;
    _webHiddenSinceMs = null;
    _webTimeoutLikely = false;
    _cachedSignals = null;
    _cachedHealth = null;
    _supervisor = TripSupervisor(gateway: _deps.gateway);
    _samplingMode = SamplingMode.waiting;
    _set(tripReduce(_state, TripEvent.tapStart));

    void phase(SharePhase phase, SharePhaseStatus status, {String? errorCode}) {
      try {
        onPhase?.call(phase, status, errorCode: errorCode);
      } catch (_) {
        // Progress reporting never breaks the start flow.
      }
    }

    bool aborted() => _cancelled || _disposed;

    phase(SharePhase.consent, SharePhaseStatus.active);
    final ConsentResult consent = await ensureConsent(
      currentVersion: _deps.consentVersion,
      store: _deps.consentStore,
      showSheet: resume ? () async => false : showConsent,
      postConsents: () async {
        final Result<String> reg = await _deps.api.ensureRegistered();
        if (reg is Err<String>) {
          return Err<bool>(reg.failure);
        }
        final Result<bool> posted = await _deps.api.postConsents(
          (reg as Ok<String>).value,
          _deps.consentVersion,
        );
        if (posted is Err<bool> &&
            posted.failure is ServerFailure &&
            (posted.failure as ServerFailure).code == 'auth') {
          final Result<String> renewed = await _registerAndRecordConsent();
          return renewed is Ok<String>
              ? const Ok<bool>(true)
              : Err<bool>((renewed as Err<String>).failure);
        }
        return posted;
      },
    );
    if (aborted()) {
      phase(SharePhase.consent, SharePhaseStatus.failed, errorCode: 'cancel');
      _failReason = StartFailure.declined;
      _set(tripReduce(_state, TripEvent.consentDeclined));
      return false;
    }
    if (consent == ConsentResult.declined) {
      phase(SharePhase.consent, SharePhaseStatus.failed, errorCode: 'declined');
      _failReason = StartFailure.declined;
      _set(tripReduce(_state, TripEvent.consentDeclined));
      return false;
    }
    // offlinePending continues like granted: local acceptance is stored
    // and the trip attempt still runs. The server consent guard answers
    // 403 when the record is truly missing, reported at the start phase.
    // Failing here would skip permission and GPS for users whose POST
    // merely raced a bad network.
    phase(SharePhase.consent, SharePhaseStatus.done);
    _set(tripReduce(_state, TripEvent.consentAccepted));

    phase(SharePhase.permission, SharePhaseStatus.active);
    if (!resume) {
      await showPermissions();
      if (aborted()) {
        phase(
          SharePhase.permission,
          SharePhaseStatus.failed,
          errorCode: 'cancel',
        );
        _failReason = StartFailure.declined;
        _set(tripReduce(_state, TripEvent.permissionsDenied));
        return false;
      }
    }
    // Resume checks without prompting: a background process restart must
    // never open an OS dialog. A fresh start asks for the grant.
    final LocationPermissionState perm = resume
        ? await _deps.gateway.check()
        : await _deps.gateway.request();
    if (aborted()) {
      phase(
        SharePhase.permission,
        SharePhaseStatus.failed,
        errorCode: 'cancel',
      );
      _failReason = StartFailure.declined;
      _set(tripReduce(_state, TripEvent.permissionsDenied));
      return false;
    }
    if (perm != LocationPermissionState.granted) {
      phase(
        SharePhase.permission,
        SharePhaseStatus.failed,
        errorCode: 'denied',
      );
      _failReason = StartFailure.permission;
      _set(tripReduce(_state, TripEvent.permissionsDenied));
      return false;
    }
    // Approximate-only grants report coarse fixes that never pass the
    // publish gate, so fail here with guidance instead of stalling 60 s
    // at "waiting for GPS". Fail-open on a broken check. See D67.
    bool precise = true;
    try {
      precise = await _deps.gateway.preciseAccuracy();
    } catch (_) {
      precise = true;
    }
    if (!precise) {
      phase(
        SharePhase.permission,
        SharePhaseStatus.failed,
        errorCode: 'imprecise',
      );
      _failReason = StartFailure.imprecise;
      _set(tripReduce(_state, TripEvent.permissionsDenied));
      return false;
    }
    phase(SharePhase.permission, SharePhaseStatus.done);
    _set(tripReduce(_state, TripEvent.permissionsGranted));

    phase(SharePhase.register, SharePhaseStatus.active);
    final Result<String> reg;
    try {
      reg = await _deps.api.ensureRegistered();
    } catch (_) {
      // The typed client returns Result; anything thrown is unexpected
      // transport trouble. Report it instead of failing silently.
      phase(SharePhase.register, SharePhaseStatus.failed, errorCode: 'offline');
      await _stopLocal();
      _failReason = StartFailure.offline;
      _set(const TripIdle());
      return false;
    }
    if (aborted()) {
      phase(SharePhase.register, SharePhaseStatus.failed, errorCode: 'cancel');
      await _stopLocal();
      _failReason = StartFailure.declined;
      _set(const TripIdle());
      return false;
    }
    if (reg is Err<String>) {
      final StartFailure reason = _classify(reg.failure);
      final String code = _codeOf(reg.failure);
      _lastErrorCode = code;
      phase(SharePhase.register, SharePhaseStatus.failed, errorCode: code);
      await _stopLocal();
      _failReason = reason;
      _set(const TripIdle());
      return false;
    }
    phase(SharePhase.register, SharePhaseStatus.done);
    String token = (reg as Ok<String>).value;
    // Serialize against the previous trip's native teardown: the
    // geolocator foreground service is process-wide, and subscribing
    // before the old cancel completes flickers or kills the new service
    // (no notification, no background fixes). Bounded wait; a stuck
    // teardown never blocks sharing forever.
    try {
      await LocationService.awaitQuiescent().timeout(
        const Duration(seconds: 3),
      );
    } catch (_) {
      // Best effort: proceed with the new subscription regardless.
    }
    if (aborted()) {
      phase(SharePhase.gps, SharePhaseStatus.failed, errorCode: 'cancel');
      await _stopLocal();
      _failReason = StartFailure.declined;
      _set(const TripIdle());
      return false;
    }
    // Wait for the first accepted fix so POST /v1/trip carries real
    // coordinates inside the bbox. Single subscription: the run loop
    // reuses the same broadcast stream below.
    _locations = _deps.locations();
    _locations!.onLifecycleChanged = _onLifecycleChanged;
    final Stream<TripFix> stream;
    try {
      stream = _locations!.fixes(
        mode: SamplingMode.waiting,
        lineLabel: _lineLabel,
      );
    } catch (_) {
      phase(SharePhase.gps, SharePhaseStatus.failed, errorCode: 'service');
      await _stopLocal();
      _failReason = StartFailure.service;
      _lastErrorCode = 'service';
      _set(const TripIdle());
      return false;
    }
    phase(SharePhase.gps, SharePhaseStatus.active);
    // Anchor on the first good fix (at or under [firstFixGoodAccuracyM])
    // when one arrives inside the GPS window, else the best-seen
    // accepted fix. A lone coarse fix no longer anchors the vehicle when
    // a good one follows seconds later; the window bound is unchanged.
    TripFix? first;
    TripFix? best;
    final int gpsDeadlineMs =
        _deps.clock.nowMs() + firstFixTimeout.inMilliseconds;
    try {
      while (first == null) {
        final int remainingMs = gpsDeadlineMs - _deps.clock.nowMs();
        if (remainingMs <= 0) {
          break;
        }
        TripFix next;
        try {
          next = await stream.first.timeout(
            Duration(milliseconds: remainingMs),
          );
        } on TimeoutException {
          // Window elapsed with no further fix: fall through to the
          // best-seen fallback below.
          break;
        }
        if (best == null || next.accuracyM < best.accuracyM) {
          best = next;
        }
        if (next.accuracyM <= firstFixGoodAccuracyM) {
          first = next;
        }
      }
    } on StateError {
      // The stream closed without a fix: Cancelar or dispose.
      phase(SharePhase.gps, SharePhaseStatus.failed, errorCode: 'cancel');
      await _stopLocal();
      _failReason = StartFailure.declined;
      _set(const TripIdle());
      return false;
    }
    first ??= best;
    if (aborted()) {
      phase(SharePhase.gps, SharePhaseStatus.failed, errorCode: 'cancel');
      await _stopLocal();
      _failReason = StartFailure.declined;
      _set(const TripIdle());
      return false;
    }
    if (first == null) {
      phase(SharePhase.gps, SharePhaseStatus.failed, errorCode: 'gps-timeout');
      await _stopLocal();
      _failReason = StartFailure.noGps;
      _set(const TripIdle());
      return false;
    }
    phase(SharePhase.gps, SharePhaseStatus.done);
    phase(SharePhase.start, SharePhaseStatus.active);
    Result<TripInstruction> started;
    try {
      started = await _deps.api.startTrip(
        token,
        lineId: lineId,
        lat: first.lat,
        lng: first.lng,
        accuracyM: first.accuracyM,
        batteryPct: first.batteryPct,
        charging: first.charging,
        resume: resume,
      );
      if (started is Err<TripInstruction> &&
          started.failure is ServerFailure &&
          (started.failure as ServerFailure).code == 'auth') {
        final Result<String> renewed = await _registerAndRecordConsent();
        if (renewed is Err<String>) {
          started = Err<TripInstruction>(renewed.failure);
        } else {
          token = (renewed as Ok<String>).value;
          started = await _deps.api.startTrip(
            token,
            lineId: lineId,
            lat: first.lat,
            lng: first.lng,
            accuracyM: first.accuracyM,
            batteryPct: first.batteryPct,
            charging: first.charging,
            resume: resume,
          );
        }
      }
    } catch (_) {
      phase(SharePhase.start, SharePhaseStatus.failed, errorCode: 'offline');
      await _stopLocal();
      _failReason = StartFailure.offline;
      _set(tripReduce(_state, TripEvent.startFailed));
      _set(const TripIdle());
      return false;
    }

    if (started is Err<TripInstruction>) {
      await _stopLocal();
      final AppFailure failure = started.failure;
      final String code = _codeOf(failure);
      _lastErrorCode = code;
      phase(SharePhase.start, SharePhaseStatus.failed, errorCode: code);
      _failReason = _classify(failure);
      if (failure is ServerFailure && failure.code == 'consent') {
        // Server never recorded our consent: forget the confirmation so
        // the next tap reposts before retrying the start.
        await _deps.consentStore.clearPosted();
      }
      _set(tripReduce(_state, TripEvent.startFailed));
      _set(const TripIdle());
      return false;
    }
    if (aborted()) {
      // Cancelar raced the create POST: the server record exists but the
      // rider already left. End it best-effort instead of opening a
      // zombie trip that never pings and never auto-ends (the supervisor
      // is gone, so the rounds early-return forever).
      phase(SharePhase.start, SharePhaseStatus.failed, errorCode: 'cancel');
      await _finish(token, TripEndKind.user, null);
      _failReason = StartFailure.declined;
      return false;
    }
    phase(SharePhase.start, SharePhaseStatus.done);
    final int nowMs = _deps.clock.nowMs();
    _startedAtMs = resume ? (resumedStartedAtMs ?? nowMs) : nowMs;
    _supervisor?.begin(_startedAtMs!);
    _set(tripReduce(_state, TripEvent.startConfirmed));
    final int firstIntervalS = (started as Ok<TripInstruction>).value.intervalS;
    _intervalS = firstIntervalS;
    // Startup handshake: the foreground service must still be attached
    // after the create POST, with an open fix stream that already produced
    // a fix. If the native subscription died between the first fix and now
    // (teardown race, OS kill), fail visibly instead of showing sharing with
    // no notification and no background fixes.
    final LocationService? startedLocations = _locations;
    if (startedLocations == null ||
        !startedLocations.hasActiveSubscription ||
        !startedLocations.hasOpenFixStream ||
        !startedLocations.hasProducedFix) {
      phase(SharePhase.start, SharePhaseStatus.failed, errorCode: 'service');
      await _stopLocal();
      _failReason = StartFailure.service;
      _lastErrorCode = 'service';
      _set(const TripIdle());
      return false;
    }
    // Persist only genuinely started trips, after the handshake, so a
    // failed start cannot auto-resume on the next launch. Best effort: a
    // storage error never fails the start.
    await _persistIntent(nowMs: nowMs, lastAliveAtMs: nowMs, force: true);
    _active = this;
    // The create POST already sent the start fix to the server, so it is
    // the first send-time teleport baseline. Do not treat the next
    // accepted fix as if it had no previous position.
    _lastSentFix = first;
    _runLoop(token, stream, firstIntervalS);
    return true;
  }

  /// Resumes the interrupted trip in [intent] without prompting. The
  /// caller decides whether the intent is still valid with
  /// `canResumeTrip`; this method only re-establishes the server record
  /// and the local sharing loop. [firstFixTimeout] bounds the GPS wait.
  Future<bool> resumeTrip(
    TripIntent intent, {
    Duration firstFixTimeout = const Duration(seconds: 15),
  }) {
    return startTrip(
      lineId: intent.lineId,
      lineLabel: intent.lineLabel,
      resumedStartedAtMs: intent.startedAtMs,
      resume: true,
      showConsent: () async => false,
      showPermissions: () async {},
      firstFixTimeout: firstFixTimeout,
    );
  }

  void _runLoop(String token, Stream<TripFix> stream, int firstIntervalS) {
    _activeToken = token;
    _tripGen++;
    _intervalS = firstIntervalS;
    _lastSendStartMs = _deps.clock.nowMs();
    _pendingFix = null;
    _lastSentAcceptedAtMs = 0;
    _ping = PingClient(
      send: (Map<String, dynamic> fix) async {
        _lastPingSentAtMs = _deps.clock.nowMs();
        final Result<TripInstruction> res = await _deps.api.pingTrip(
          token,
          seq: fix['seq'] as int,
          lat: fix['lat'] as double,
          lng: fix['lng'] as double,
          speedMps: fix['spd'] as double,
          heading: fix['hdg'] as double?,
          accuracyM: fix['acc'] as double,
          batteryPct: fix['bat'] as int,
          charging: fix['chg'] as bool,
          role: _serverRole(),
        );
        if (res is Err<TripInstruction>) {
          final AppFailure failure = res.failure;
          // Terminal record states surface as outcomes so the trip ends
          // (auth) or revives (gone); everything transient retries with
          // backoff. Collapsing them all to status 0 left trips stuck
          // offline forever on a deleted record.
          if (failure is ServerFailure && failure.code == 'gone') {
            return const PingReply(status: 404);
          }
          if (failure is ServerFailure && failure.code == 'auth') {
            return const PingReply(status: 401);
          }
          return const PingReply(status: 0);
        }
        final TripInstruction inst = (res as Ok<TripInstruction>).value;
        return PingReply(
          status: 200,
          role: inst.role,
          intervalS: inst.intervalS,
          end: inst.end,
        );
      },
      refreshToken: () async {
        await _deps.api.ensureRegistered();
      },
      random: Random.secure(),
      delay: (Duration d) => Future<void>.delayed(d),
    );
    _fixSub = stream.listen((TripFix fix) {
      if (_webHidden) {
        return;
      }
      // A fix accepted before a hidden period can sit in the stream queue
      // and surface after recovery. Do not publish a position that is
      // already past the freshness gate.
      if (_deps.clock.nowMs() - fix.acceptedAtMs > fixMaxAgeMs) {
        return;
      }
      if (!_onFix(fix)) {
        return;
      }
      // Latest-wins pending fix; the scheduler decides when to send.
      _pendingFix = fix;
      _trySendDue();
    });
    // Supervision cadence: thresholds are minutes-scale (5 min GPS-off,
    // 3-poll permission debounce), so 30 s keeps every guarantee while
    // cutting platform-channel wakeups 3x versus 10 s.
    _autoEndTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_checkAutoEnd(token));
    });
    // GNSS quality rides along for diagnosis only: it never gates a fix
    // and never reaches the server. Notifies only when the displayed
    // satellite count changes, so the 1 Hz native stream does not
    // rebuild the trip screen every second. See D69.
    _gnssSub = watchGnssQuality(reader: _deps.gnssReader)
        .listen((GnssQuality q) {
          if (_disposed) {
            return;
          }
          final int? prev = _lastGnssQuality?.satsUsed;
          _lastGnssQuality = q;
          if (prev != q.satsUsed) {
            notifyListeners();
          }
        }, onError: (_) {});
    _armSendTimer();
  }

  void _armSendTimer() {
    _sendTimer?.cancel();
    if (_disposed || !tripInProgress(_state)) {
      _sendTimer = null;
      return;
    }
    final int intervalMs = (_intervalS ?? 5) * 1000;
    final int target = _lastSendStartMs + intervalMs;
    final int now = _deps.clock.nowMs();
    int delay = target - now;
    if (delay < 0) {
      delay = 0;
    }
    _sendTimer = _deps.createTimer(Duration(milliseconds: delay), () {
      unawaited(_onSendTick());
    });
  }

  Future<void> _onSendTick() async {
    _trySendDue();
  }

  void _trySendDue() {
    if (_disposed || !tripInProgress(_state)) {
      return;
    }
    final int now = _deps.clock.nowMs();
    final int intervalMs = (_intervalS ?? 5) * 1000;
    if (now - _lastSendStartMs < intervalMs) {
      _armSendTimer();
      return;
    }
    if (_ping?.inFlight == true) {
      // The fired timer is consumed; the outcome re-arms. Keep state honest.
      _sendTimer = null;
      return;
    }
    if (_supervisor?.imprecise ?? false) {
      while (_lastSendStartMs + intervalMs <= now) {
        _lastSendStartMs += intervalMs;
      }
      _armSendTimer();
      return;
    }
    final TripFix? fix = _pendingFix;
    if (fix == null ||
        now - fix.acceptedAtMs > fixMaxAgeMs ||
        fix.acceptedAtMs <= _lastSentAcceptedAtMs) {
      while (_lastSendStartMs + intervalMs <= now) {
        _lastSendStartMs += intervalMs;
      }
      _armSendTimer();
      return;
    }
    // Compare against the last fix the server actually stored. Accepted
    // fixes that were never sent must not move this baseline: several
    // short sub-200 m moves inside one send interval can otherwise add
    // up to a server teleport and strike the trip.
    final String? implausible = implausibleReason(fix, _lastSentFix);
    if (implausible != null) {
      Log.d('fix implausible: $implausible');
      while (_lastSendStartMs + intervalMs <= now) {
        _lastSendStartMs += intervalMs;
      }
      _armSendTimer();
      return;
    }
    _lastSentAcceptedAtMs = fix.acceptedAtMs;
    _sendFix(fix);
    _armSendTimer();
  }

  void _sendFix(TripFix fix) {
    final int gen = _tripGen;
    final String? token = _activeToken;
    _lastPingSentAtMs = _deps.clock.nowMs();
    _lastSendStartMs = _lastPingSentAtMs;
    _ping?.queue(_fixBody(fix), (PingOutcome o) {
      if (gen == _tripGen && token != null) {
        if (o.end == null) {
          _lastSentFix = fix;
        }
        _onOutcome(token, o);
      }
    });
  }

  bool _onFix(TripFix fix) {
    // Client-side plausibility gate mirroring the server: never store,
    // queue, send, or reuse an implausible fix. The last good fix stays
    // the baseline, so a bad fix cannot end the trip as abuse.
    final TripFix? previous = _lastFix;
    final String? reason = implausibleReason(fix, previous);
    if (reason != null) {
      Log.d('fix implausible: $reason');
      return false;
    }
    _lastFix = fix;
    final TripSupervisor? supervisor = _supervisor;
    if (supervisor == null) {
      return true;
    }
    _lastAccuracyM = fix.accuracyM;
    _lastBatteryPct = fix.batteryPct;
    _lastCharging = fix.charging;
    final bool hadPrompt = supervisor.promptVisible;
    supervisor.onFix(fix, _deps.clock.nowMs());
    if (supervisor.promptVisible != hadPrompt) {
      notifyListeners();
    }
    return true;
  }

  String _serverRole() {
    final TripRole? role = activeRole(_state);
    switch (role) {
      case TripRole.leader:
        return 'L';
      case TripRole.follower:
        return 'F';
      case TripRole.waiting:
      case TripRole.offlineSaver:
      case null:
        return 'W';
    }
  }

  Map<String, dynamic> _fixBody(TripFix fix) {
    return <String, dynamic>{
      'seq': fix.seq,
      'lat': fix.lat,
      'lng': fix.lng,
      'spd': fix.speedMps,
      'hdg': fix.heading,
      'acc': fix.accuracyM,
      'bat': fix.batteryPct,
      'chg': fix.charging,
    };
  }

  /// Test-only: queues the last accepted fix for immediate send, bypassing
  /// the server-interval pacing slot. The button that calls this exists
  /// only behind the `FORCE_PING_BUTTON` dart-define (default false), so
  /// production builds never expose it. Returns false when no trip runs
  /// or no fix arrived yet. A tap with no newer fix resends the latest
  /// one, which the server answers as a duplicate without changing state,
  /// so the full HTTP path is still exercised. Do not spam it: the
  /// per-device ping bucket (30/min) still applies.
  bool forcePingNow() {
    final TripFix? fix = _lastFix;
    final PingClient? ping = _ping;
    final String? token = _activeToken;
    if (fix == null || ping == null || token == null) {
      return false;
    }
    if (!tripInProgress(_state)) {
      return false;
    }
    final String? implausible = implausibleReason(fix, _lastSentFix);
    if (implausible != null) {
      Log.d('fix implausible: $implausible');
      return false;
    }
    _pendingFix = fix;
    _lastSentAcceptedAtMs = 0;
    _lastSendStartMs = 0;
    if (ping.inFlight) {
      final int gen = _tripGen;
      ping.queue(_fixBody(fix), (PingOutcome o) {
        if (gen == _tripGen) {
          if (o.end == null) {
            _lastSentFix = fix;
          }
          _onOutcome(token, o);
        }
      });
    } else {
      _sendFix(fix);
    }
    _armSendTimer();
    return true;
  }

  void _onOutcome(String token, PingOutcome outcome) {
    if (_disposed) {
      return;
    }
    final String? end = outcome.end;
    if (end != null) {
      if (end == 'gone' && _reviving) {
        // A revive is already re-creating the record; late duplicates of
        // the outcome that triggered it change nothing.
        return;
      }
      if (end == 'gone' && _webTimeoutLikely) {
        // The page returned after a hide long enough for the server
        // timeout. The record is gone, and reviving it with the last fix
        // would present a new trip as if sharing had continued.
        _webTimeoutLikely = false;
        unawaited(_finish(token, TripEndKind.automatic, 'timeout'));
        return;
      }
      if (end == 'gone') {
        final int now = _deps.clock.nowMs();
        final int? startedAtMs = _startedAtMs;
        if (startedAtMs != null && now - startedAtMs >= tripMaxMs) {
          // The revive would create a trip that is already past the cap.
          unawaited(_finish(token, TripEndKind.automatic, 'max'));
          return;
        }
        if (now < _reviveNotBeforeMs) {
          // Backoff after a transient revive failure: stay active and
          // offline instead of ending a recoverable trip.
          return;
        }
        final int? line = _lineId;
        final TripFix? fix = _lastFix;
        if (line != null && fix != null && tripInProgress(_state)) {
          // Our own late trip-end or a server restart can delete a live
          // trip's record, and the next ping 404s. Re-create it instead
          // of dropping a healthy trip; transient failures back off.
          _reviving = true;
          unawaited(_revive(token, line, fix, end));
          return;
        }
      }
      void finish() async {
        await _finish(token, _kindFor(end), end);
      }

      finish();
      return;
    }
    _intervalS = outcome.intervalS;
    final int intervalMs = outcome.intervalS * 1000;
    final int now = _deps.clock.nowMs();
    // A successful outcome re-arms the revive attempt budget: a later
    // `gone` starts a fresh sequence instead of a long backoff.
    _reviveAttempts = 0;
    _reviveNotBeforeMs = 0;
    unawaited(
      _persistIntent(
        nowMs: _deps.clock.nowMs(),
        lastAliveAtMs: _deps.clock.nowMs(),
      ),
    );
    // The outcome runs while the ping is still in flight, so a pending fix
    // cannot be sent here; the timer armed at lastSendStart + interval
    // handles a slow response. Advance the slot only when overdue so the
    // next tick does not spin immediately.
    while (_lastSendStartMs + intervalMs <= now) {
      _lastSendStartMs += intervalMs;
    }
    _armSendTimer();
    _webTimeoutLikely = false;
    final TripSupervisor? supervisor = _supervisor;
    if (supervisor == null) {
      _trySendDue();
      return;
    }
    supervisor.onPingSuccess(_deps.clock.nowMs());
    if (isOffline) {
      _set(tripReduce(_state, TripEvent.wentOnline));
    }
    if (outcome.role == 'L') {
      _set(tripReduce(_state, TripEvent.roleLeader));
    } else if (outcome.role == 'F') {
      _set(tripReduce(_state, TripEvent.roleFollower));
    }
    unawaited(_applyRound(supervisor, token: token));
    _trySendDue();
  }

  /// Re-creates the server trip after a spurious `gone`. The ping loop
  /// keeps running meanwhile, so sharing never visibly stops on a won
  /// race. Transient failures keep the trip active, set offline, and retry
  /// after a 5/10/20/40/60 s backoff; definitive failures end the trip
  /// like the outcome that triggered the revive. If the user ended the
  /// trip while the revive was in flight, the orphan record is cleaned up
  /// instead of adopted.
  Future<void> _revive(
    String token,
    int lineId,
    TripFix fix,
    String end,
  ) async {
    final int gen = _tripGen;
    try {
      final Result<TripInstruction> res = await _deps.api.startTrip(
        token,
        lineId: lineId,
        lat: fix.lat,
        lng: fix.lng,
        accuracyM: fix.accuracyM,
        batteryPct: fix.batteryPct,
        charging: fix.charging,
        resume: true,
      );
      if (_disposed) {
        return;
      }
      if (gen != _tripGen) {
        // The trip ended or a newer one started while the resume POST was
        // in flight. Never adopt the instruction, bump the generation, or
        // finish the newer trip. If nothing is active, close the orphan
        // record this revive just created.
        if (res is Ok<TripInstruction> && _state is TripIdle) {
          await _endOrphan(token);
        }
        return;
      }
      if (!tripInProgress(_state)) {
        await _finish(token, TripEndKind.user, null);
        return;
      }
      if (res is Ok<TripInstruction>) {
        // New generation: pings sent while the record was gone return
        // stale 404s that must not touch the revived trip.
        _reviveAttempts = 0;
        _reviveNotBeforeMs = 0;
        // This revive completed; clear its flag before the bump so the
        // finally below cannot leave a newer revive marked in flight.
        _reviving = false;
        _tripGen++;
        final TripInstruction inst = res.value;
        _onOutcome(
          token,
          PingOutcome(role: inst.role, intervalS: inst.intervalS),
        );
        return;
      }
      final AppFailure failure = (res as Err<TripInstruction>).failure;
      if (_isTransientReviveFailure(failure)) {
        _onReviveTransientFailure();
        return;
      }
      if (failure is ServerFailure && failure.code == 'consent') {
        await _deps.consentStore.clearPosted();
        if (_disposed || gen != _tripGen) {
          return;
        }
      }
      await _finish(token, _kindFor(end), end);
    } catch (_) {
      if (_disposed || gen != _tripGen) {
        return;
      }
      // A thrown transport error is transient while the trip is live.
      if (!tripInProgress(_state)) {
        await _finish(token, TripEndKind.user, null);
        return;
      }
      _onReviveTransientFailure();
    } finally {
      // Only a revive that still owns the current generation may clear the
      // in-flight flag; a late stale revive must not unblock a newer one.
      if (gen == _tripGen) {
        _reviving = false;
      }
    }
  }

  /// Best-effort DELETE for a server record created by a revive whose trip
  /// generation no longer exists. Only called when no trip is active or
  /// starting, so it can never close a newer trip's record.
  Future<void> _endOrphan(String token) async {
    try {
      await _deps.api.endTrip(token).timeout(const Duration(seconds: 5));
    } catch (_) {
      // Best effort only.
    }
  }

  /// True when a failed revive may succeed on a later attempt. Rate,
  /// quota, capacity, and maintenance limits are server-side throttles,
  /// not a dead record, so they never end a healthy trip. Bodyless 5xx
  /// responses (proxies, restarts) surface as `unknown`/`server`/
  /// `internal`/`unavailable` and are transient for the same reason.
  bool _isTransientReviveFailure(AppFailure failure) {
    if (failure is NetworkFailure ||
        failure is StorageFailure ||
        failure is LocationFailure) {
      return true;
    }
    if (failure is ServerFailure) {
      switch (failure.code) {
        case 'rate':
        case 'quota':
        case 'capacity':
        case 'maint':
        case 'unknown':
        case 'server':
        case 'internal':
        case 'unavailable':
          return true;
      }
    }
    return false;
  }

  /// Keeps the trip alive after a transient revive failure: bump the
  /// attempt budget, back off 5/10/20/40/60 s, show offline, and let the
  /// send timer drive the next attempt. The persisted intent remains.
  void _onReviveTransientFailure() {
    _reviveAttempts += 1;
    const List<int> stepsS = <int>[5, 10, 20, 40, 60];
    final int stepS = stepsS[(_reviveAttempts - 1).clamp(0, stepsS.length - 1)];
    _reviveNotBeforeMs = _deps.clock.nowMs() + stepS * 1000;
    if (!isOffline) {
      _set(tripReduce(_state, TripEvent.wentOffline));
    }
    _armSendTimer();
  }

  TripEndKind _kindFor(String end) {
    switch (end) {
      case 'idle':
      case 'timeout':
        return TripEndKind.automatic;
      case 'abuse':
        return TripEndKind.abuse;
      default:
        return TripEndKind.server;
    }
  }

  Future<void> _checkAutoEnd(String token) async {
    final TripSupervisor? supervisor = _supervisor;
    if (_disposed ||
        _checking ||
        _startedAtMs == null ||
        supervisor == null ||
        !tripInProgress(_state)) {
      return;
    }
    final int gen = _tripGen;
    _checking = true;
    try {
      await supervisor.pollEnvironment(_deps.clock.nowMs());
      if (_disposed || gen != _tripGen) {
        // The round belongs to a trip that already ended: never apply it
        // to the current one.
        return;
      }
      await _applyRound(supervisor, token: token);
    } finally {
      _checking = false;
    }
  }

  /// Applies one supervision round: ends, offline flips, sampling, prompt.
  Future<void> _applyRound(TripSupervisor supervisor, {String? token}) async {
    if (_disposed || _startedAtMs == null || !tripInProgress(_state)) {
      return;
    }
    final int gen = _tripGen;
    // Mid-trip subscription invariant: the fix broadcast must stay open
    // with a native subscription attached. If it is gone (unexpected
    // teardown, OS kill that the stream callbacks missed), end visibly
    // instead of showing sharing that sends nothing. Never silent. While
    // the app is backgrounded a dead stream cannot be recovered (Android
    // denies background foreground-service starts), so wait for the resume
    // and its single retry instead of ending a recoverable trip.
    final LocationService? liveLocations = _locations;
    if (liveLocations == null) {
      await _endForService(token);
      return;
    }
    if (!liveLocations.recoveryDeferred &&
        (!liveLocations.hasOpenFixStream ||
            !liveLocations.hasActiveSubscription)) {
      await _endForService(token);
      return;
    }
    // A stream that never produced a fix after two full stall windows is a
    // silent trip even if the native subscription still looks attached.
    final int? startedAtMs = _startedAtMs;
    if (!liveLocations.hasProducedFix &&
        startedAtMs != null &&
        _deps.clock.nowMs() - startedAtMs > 2 * liveLocations.stallWindowMs) {
      await _endForService(token);
      return;
    }
    final bool hadPrompt = supervisor.promptVisible;
    final bool hadImprecise = supervisor.imprecise;
    final Supervision round = supervisor.evaluate(
      role: _serverRole(),
      failures: _ping?.consecutiveFailures ?? 0,
      wasOffline: isOffline,
      startedAtMs: _startedAtMs!,
      nowMs: _deps.clock.nowMs(),
    );
    final AutoEndReason? reason = round.endReason;
    if (reason != null && token != null) {
      final TripEndKind kind =
          reason == AutoEndReason.permissionRevoked ||
              reason == AutoEndReason.gpsOff
          ? TripEndKind.permission
          : TripEndKind.automatic;
      await _finish(token, kind, _detailFor(reason));
      return;
    }
    if (round.offline && !isOffline) {
      _set(tripReduce(_state, TripEvent.wentOffline));
    }
    final LocationService? locations = _locations;
    if (locations != null) {
      final SamplingMode mode = await locations.requestMode(
        round.wanted,
        _deps.clock.nowMs(),
      );
      if (_disposed || gen != _tripGen) {
        // A newer trip owns the sampling mode now.
        return;
      }
      _samplingMode = mode;
    }
    if (supervisor.promptVisible != hadPrompt ||
        supervisor.imprecise != hadImprecise) {
      notifyListeners();
    }
  }

  /// Ends the trip because the location service cannot keep sharing.
  /// With a token the server record is closed but the intent survives: a
  /// service failure is recoverable, so a restart may offer resume.
  /// Without a token the local resources are stopped and the same end
  /// card is shown, also keeping the intent.
  Future<void> _endForService(String? token) async {
    if (token != null) {
      await _finish(token, TripEndKind.automatic, 'service', keepIntent: true);
      return;
    }
    await _stopLocal();
    _endKind = TripEndKind.automatic;
    _endDetail = 'service';
    _set(const TripIdle());
  }

  String _detailFor(AutoEndReason reason) {
    switch (reason) {
      case AutoEndReason.permissionRevoked:
        return 'permission';
      case AutoEndReason.gpsOff:
        return 'gps';
      case AutoEndReason.walkingTimeout:
        return 'walking';
      case AutoEndReason.maxDuration:
        return 'max';
    }
  }

  /// Runs one auto-end evaluation with the active trip token.
  /// Test hook: the periodic timer owns this in production.
  @visibleForTesting
  Future<void> checkAutoEndForTest() async {
    final String? token = _activeToken;
    if (token != null) {
      await _checkAutoEnd(token);
    }
  }

  /// Feeds one accepted fix through the slow-speed tracker. Test hook:
  /// production fixes arrive from the location stream.
  @visibleForTesting
  void onFixForTest(TripFix fix) {
    _onFix(fix);
  }

  /// RF16: the user confirms they are still on the bus. Hides the prompt
  /// and restarts the slow-speed clock for another 15 minutes. Ignored
  /// after dispose: the dialog can outlive the route.
  void confirmStillRiding() {
    if (_disposed) {
      return;
    }
    _supervisor?.confirmStillRiding();
    notifyListeners();
  }

  /// RF16: the user confirms they left the bus. Ends the trip as a user end.
  Future<void> confirmLeftBus() async {
    await endTrip();
  }

  /// Ends the trip now: clears the intent, stops the service, then
  /// best-effort server end.
  Future<void> endTrip() async {
    await _clearIntent();
    final String? token = await _token();
    _set(tripReduce(_state, TripEvent.tapEnd));
    await _stopLocal();
    if (token != null) {
      try {
        await _deps.api.endTrip(token).timeout(const Duration(seconds: 5));
      } catch (_) {
        // Best effort only.
      }
    }
    _endKind = TripEndKind.user;
    _set(tripReduce(_state, TripEvent.endConfirmed));
  }

  Future<void> _finish(
    String token,
    TripEndKind kind,
    String? detail, {
    bool keepIntent = false,
  }) async {
    if (_disposed) {
      return;
    }
    final int gen = _tripGen;
    if (!keepIntent) {
      await _clearIntent();
    }
    if (_disposed || gen != _tripGen) {
      // A newer trip generation owns the controller now. Never stop the
      // service or apply this end to it.
      return;
    }
    await _stopLocal();
    try {
      await _deps.api.endTrip(token).timeout(const Duration(seconds: 5));
    } catch (_) {
      // Best effort only.
    }
    _endKind = kind;
    _endDetail = detail;
    if (_state is TripActive) {
      _set(tripReduce(_state, TripEvent.tapEnd));
    }
    _set(const TripIdle());
  }

  Future<void> _stopLocal() async {
    if (_active == this) {
      _active = null;
    }
    _autoEndTimer?.cancel();
    _autoEndTimer = null;
    _sendTimer?.cancel();
    _sendTimer = null;
    _activeToken = null;
    _tripGen++;
    _webHidden = false;
    _webHiddenSinceMs = null;
    _webTimeoutLikely = false;
    _intervalS = null;
    _supervisor?.reset();
    _supervisor = null;
    final StreamSubscription<TripFix>? sub = _fixSub;
    _fixSub = null;
    if (sub != null) {
      unawaited(sub.cancel().then((_) {}, onError: (_) {}));
    }
    final LocationService? locations = _locations;
    _locations = null;
    if (locations != null) {
      // The service outlives this controller instance only until stop; a
      // resume callback after that must not run recovery on a dead trip.
      locations.onLifecycleChanged = null;
      // Awaited: the teardown registers in the process-wide gate so the
      // next trip cannot subscribe until the native foreground-service
      // disable completes. Bounded by the service timeout (2 s).
      try {
        await locations.stop();
      } catch (_) {
        // Best effort: teardown never fails a trip.
      }
    }
    final StreamSubscription<GnssQuality>? gnss = _gnssSub;
    _gnssSub = null;
    _lastGnssQuality = null;
    if (gnss != null) {
      unawaited(gnss.cancel().then((_) {}, onError: (_) {}));
    }
    // Invalidate the pump first: a retry parked in backoff must not wake
    // up and apply a stale fix to the next trip's server record.
    _ping?.close();
    _ping = null;
  }

  Future<String?> _token() async {
    try {
      final Result<String> reg = await _deps.api.ensureRegistered();
      if (reg is Ok<String>) {
        return reg.value;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Whether dispose has run. Late ping outcomes and auto-end checks
  /// after the trip screen is gone are ignored instead of notifying.
  bool _disposed = false;

  /// Trip generation: bumped on every loop start and every local stop
  /// so a late outcome from a previous trip can never end the next one
  /// (the pump outlives _stopLocal across backoff delays).
  int _tripGen = 0;

  @override
  void dispose() {
    _disposed = true;
    // Full teardown: dispose must also stop the location stream and
    // foreground service, not just the fix subscription. The direct
    // cancel below stays: the linter only recognizes it in dispose.
    _autoEndTimer?.cancel();
    _sendTimer?.cancel();
    unawaited(_fixSub?.cancel().then((_) {}, onError: (_) {}));
    unawaited(_gnssSub?.cancel().then((_) {}, onError: (_) {}));
    unawaited(_stopLocal());
    super.dispose();
  }
}
