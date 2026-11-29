@TestOn('vm')
library;

// Widget tests for the single top-right overlay rail of the line map: the
// rail children never overlap, the watermarks sit above the mode switch, and
// the layout survives 320 dp at 2x text. No map engine is mounted.
import 'dart:ui' show SemanticsAction;

import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/features/map3d/map3d_attribution.dart';
import 'package:pontual/ui/design/theme/theme.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/features/line/line_map_controls.dart';
import 'package:pontual/ui/features/map3d/map3d_tilt_button.dart';
import 'package:pontual/ui/features/map3d/map_mode_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Narrowest phone the app supports, in dp.
const Size _narrow = Size(320, 640);

/// Builds the rail inside a 320 dp wide screen with the given text scale and
/// top safe-area inset.
Widget _harness({
  required double textScale,
  double topInset = 0,
  bool withModeSwitch = true,
  bool withBuildings = false,
  bool withTilt = false,
}) {
  return ProviderScope(
    child: MaterialApp(
      theme: pontualLightTheme(),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: _narrow,
            textScaler: TextScaler.linear(textScale),
            padding: EdgeInsets.only(top: topInset),
          ),
          child: Stack(
            children: <Widget>[
              MapTopRightRail(
                modeSwitch: withModeSwitch ? const MapModeSwitch() : null,
                buildingsCredit: withBuildings
                    ? const Map3dBuildingsAttribution()
                    : null,
                tilt: withTilt
                    ? Map3dTiltButton(tilted: false, onTap: () {})
                    : null,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Fails when any two rects share a pixel.
void _expectNoOverlap(List<Rect> rects) {
  for (int i = 0; i < rects.length; i++) {
    for (int j = i + 1; j < rects.length; j++) {
      expect(
        rects[i].overlaps(rects[j]),
        isFalse,
        reason: 'rect $i ${rects[i]} overlaps rect $j ${rects[j]}',
      );
    }
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('top-right rail order at 320 dp and 2x text', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = _narrow;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _harness(textScale: 2, topInset: 24, withBuildings: true, withTilt: true),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(MapModeSwitch), findsOneWidget);
    expect(find.byType(MapAttributionChip), findsOneWidget);
    expect(find.byType(Map3dBuildingsAttribution), findsOneWidget);
    expect(find.byType(Map3dTiltButton), findsOneWidget);

    final Rect chipRect = tester.getRect(find.byType(MapAttributionChip));
    final Rect creditRect = tester.getRect(
      find.byType(Map3dBuildingsAttribution),
    );
    final Rect switchRect = tester.getRect(find.byType(MapModeSwitch));
    final Rect tiltRect = tester.getRect(find.byType(Map3dTiltButton));

    // Safe area on top of the 8 dp margin; end aligned with the 8 dp right
    // margin.
    expect(chipRect.top, moreOrLessEquals(32, epsilon: 0.5));
    expect(chipRect.right, moreOrLessEquals(312, epsilon: 0.5));
    expect(creditRect.right, moreOrLessEquals(312, epsilon: 0.5));
    expect(switchRect.right, moreOrLessEquals(312, epsilon: 0.5));
    expect(tiltRect.right, moreOrLessEquals(312, epsilon: 0.5));

    _expectNoOverlap(<Rect>[chipRect, creditRect, switchRect, tiltRect]);

    // Watermarks above the mode switch, the switch above the tilt: top to
    // bottom.
    expect(chipRect.bottom, lessThanOrEqualTo(creditRect.top));
    expect(creditRect.bottom, lessThanOrEqualTo(switchRect.top));
    expect(switchRect.bottom, lessThanOrEqualTo(tiltRect.top));

    // 8 dp rail gap between the hit boxes, top to bottom.
    expect(
      creditRect.top - chipRect.bottom,
      moreOrLessEquals(Space.x2, epsilon: 0.5),
    );
    expect(
      switchRect.top - creditRect.bottom,
      moreOrLessEquals(Space.x2, epsilon: 0.5),
    );
    expect(
      tiltRect.top - switchRect.bottom,
      moreOrLessEquals(Space.x2, epsilon: 0.5),
    );

    // The chip grows instead of clipping when the text scales up.
    expect(chipRect.height, greaterThanOrEqualTo(28));
  });

  testWidgets('every rail child keeps its own band at 2x text', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = _narrow;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _harness(textScale: 2, topInset: 24, withBuildings: true, withTilt: true),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);

    final Rect chipRect = tester.getRect(find.byType(MapAttributionChip));
    final Rect creditRect = tester.getRect(
      find.byType(Map3dBuildingsAttribution),
    );
    final Rect switchRect = tester.getRect(find.byType(MapModeSwitch));
    final Rect tiltRect = tester.getRect(find.byType(Map3dTiltButton));

    _expectNoOverlap(<Rect>[chipRect, creditRect, switchRect, tiltRect]);

    // Top to bottom: OSM chip, buildings credit, mode switch, tilt.
    expect(chipRect.bottom, lessThanOrEqualTo(creditRect.top));
    expect(creditRect.bottom, lessThanOrEqualTo(switchRect.top));
    expect(switchRect.bottom, lessThanOrEqualTo(tiltRect.top));

    for (final Rect rect in <Rect>[
      chipRect,
      creditRect,
      switchRect,
      tiltRect,
    ]) {
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(_narrow.width));
    }
  });

  testWidgets('OSM chip stays inside the rail and tappable at 1x text', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = _narrow;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_harness(textScale: 1, withModeSwitch: false));
    await tester.pump();

    expect(tester.takeException(), isNull);
    // Attribution is a rail child even without a mode switch.
    expect(find.byType(MapAttributionChip), findsOneWidget);

    final Rect chipRect = tester.getRect(find.byType(MapAttributionChip));
    // Inside the rail: never off screen, never wider than the margins leave.
    expect(chipRect.left, greaterThanOrEqualTo(0));
    expect(chipRect.width, lessThanOrEqualTo(_narrow.width - 2 * Space.x2));
    expect(chipRect.right, moreOrLessEquals(312, epsilon: 0.5));
    // The pill grows with its label instead of clipping it.
    expect(chipRect.height, greaterThanOrEqualTo(28));

    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pump();
    expect(
      find.bySemanticsLabel('© OpenStreetMap contributors'),
      findsOneWidget,
    );
    // One node: the link label plus the tap action that opens the page.
    final SemanticsNode node = tester.getSemantics(
      find.bySemanticsLabel('© OpenStreetMap contributors'),
    );
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();

    expect(
      find.descendant(
        of: find.byType(MapAttributionChip),
        matching: find.byType(GestureDetector),
      ),
      findsOneWidget,
    );
  });
}
