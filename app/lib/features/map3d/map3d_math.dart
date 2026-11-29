// ignore_for_file: public_member_api_docs

// Pure helpers for the 3D overlay parity (testable without a platform view).

import 'package:pontual/ui/features/line/line_map.dart'
    show stopTapMinZoom, stopTapRadiusDp, stopTapMaxRadiusM, metersPerDpAt;

const int map3dMaxMarkers = 20;
const int map3dMaxRouteArrows = 40;

enum Map3dCameraTarget { vehicles, route, viewer, city }

Map3dCameraTarget selectMap3dCameraTarget({
  required int vehicleCount,
  required int routePointCount,
  required bool hasViewer,
}) {
  if (vehicleCount >= 2) {
    return Map3dCameraTarget.vehicles;
  }
  if (vehicleCount == 1) {
    return Map3dCameraTarget.vehicles;
  }
  if (routePointCount >= 2) {
    return Map3dCameraTarget.route;
  }
  if (hasViewer) {
    return Map3dCameraTarget.viewer;
  }
  return Map3dCameraTarget.city;
}

double map3dStopHitRadiusM(double lat, double zoom) {
  final double r = stopTapRadiusDp * metersPerDpAt(lat, zoom);
  return r < stopTapMaxRadiusM ? r : stopTapMaxRadiusM;
}

bool map3dStopTapEnabled(double zoom) => zoom >= stopTapMinZoom;

// Aliases for compatibility with alternate naming.
const int map3dMarkerCap = map3dMaxMarkers;
const int map3dChevronCap = map3dMaxRouteArrows;
double stopHitRadiusM(double lat, double zoom) =>
    map3dStopHitRadiusM(lat, zoom);

bool map3dTiltVisible([dynamic zoomOrDataSaver, bool dataSaver = false]) {
  final bool saver = zoomOrDataSaver is bool ? zoomOrDataSaver : dataSaver;
  return !saver;
}

double map3dTiltTarget(bool tilted, bool dataSaver) {
  if (dataSaver) {
    return 0;
  }
  return tilted ? 0 : 45;
}

bool map3dUsesJump(bool disableAnimations) => disableAnimations;

bool map3dShouldReportFailure(bool alreadyReported) => !alreadyReported;

bool shouldLateVehicleRefit({
  required bool didInitialFit,
  required bool initialFitHadVehicles,
  required bool panned,
  required bool hasActiveMap,
  required bool hasVehicles,
}) =>
    didInitialFit &&
    !initialFitHadVehicles &&
    !panned &&
    hasActiveMap &&
    hasVehicles;

bool canInitialFit({required bool hasActiveMap}) => hasActiveMap;
