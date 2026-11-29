// Pure tests for the 3D tilt and fallback guards. No platform view mounted.
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/features/map3d/map3d_math.dart';

void main() {
  test('tilt visible whenever not data saver', () {
    expect(map3dTiltVisible(14.9, false), isTrue);
    expect(map3dTiltVisible(15.0, false), isTrue);
    expect(map3dTiltVisible(15.0, true), isFalse);
    expect(map3dTiltVisible(false), isTrue);
    expect(map3dTiltVisible(true), isFalse);
  });

  test('tilt target is 45 when not tilted', () {
    expect(map3dTiltTarget(false, false), 45);
  });

  test('tilt target is 0 when tilted', () {
    expect(map3dTiltTarget(true, false), 0);
  });

  test('data saver forces pitch 0', () {
    expect(map3dTiltTarget(false, true), 0);
  });

  test('reduced motion chooses jump', () {
    expect(map3dUsesJump(true), isTrue);
    expect(map3dUsesJump(false), isFalse);
  });

  test('failure reports once', () {
    expect(map3dShouldReportFailure(false), isTrue);
    expect(map3dShouldReportFailure(true), isFalse);
  });
}
