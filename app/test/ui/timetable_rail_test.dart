// Regression for the line-sheet timetable scroll: the hour rail is a
// non-scrolling column inside the parent scroll view, so the outer sheet
// scrolls through every hour row and the last time stays reachable. The
// next-hour row reveals itself once per selection through the nearest
// ancestor scrollable, and chips of one hour sit side by side.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/data/static_data/static_data.dart';
import 'package:pontual/ui/design/components/time_rail.dart';
import 'package:pontual/ui/features/timetable/timetable_tab.dart';

/// Line with four departures per hour from 05:00 to 23:45, so wrapped chip
/// lines used to exceed the old fixed 56 dp row extent.
StaticLine get _longLine {
  final List<String> times = <String>[
    for (int hour = 5; hour <= 23; hour++)
      for (final String minute in <String>['00', '15', '30', '45'])
        '${hour.toString().padLeft(2, '0')}:$minute',
  ];
  return StaticLine(
    id: 99,
    code: 'long',
    short: '99',
    name: 'Longa / Centro',
    pilot: true,
    terminals: const <String>['Centro'],
    schedules: <Map<String, dynamic>>[
      <String, dynamic>{
        'day_type': 'weekday',
        'origin': 'Centro',
        'times': times,
      },
    ],
  );
}

/// Wednesday wall clock at noon: the next departure is 12:00, far down the
/// rail, so the reveal has somewhere to scroll to. UTC 15:00 is 12:00 in
/// Sao Mateus (UTC-3).
final DateTime _midday = DateTime.utc(2026, 10, 14, 15);

/// Sheet-like embedding: the tab without its own scrollable inside the
/// outer list, as LineSheet does.
Widget _sheetLike(StaticLine line, DateTime now) {
  return MaterialApp(
    home: Scaffold(
      body: ListView(
        children: <Widget>[
          TimetableTab(line: line, now: now, scrollable: false),
        ],
      ),
    ),
  );
}

/// Sizes the test view to [size] in logical pixels.
Future<void> _useView(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.binding.setSurfaceSize(size);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    return tester.binding.setSurfaceSize(null);
  });
}

void main() {
  testWidgets('rail has no nested scrollable of its own', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_sheetLike(_longLine, _midday));
    await tester.pump();
    expect(find.byType(TimeRail), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TimeRail),
        matching: find.byType(Scrollable),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('next-hour row reveals itself without manual scrolling', (
    WidgetTester tester,
  ) async {
    // Sheet embedding: the reveal scrolls the outer line-sheet list.
    await tester.pumpWidget(_sheetLike(_longLine, _midday));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final Rect sheetRect = tester.getRect(find.text('12'));
    expect(sheetRect.top, greaterThanOrEqualTo(0));
    expect(
      sheetRect.bottom,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    expect(tester.takeException(), isNull);

    // Standalone tab: the reveal scrolls the tab's own list instead.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TimetableTab(line: _longLine, now: _midday),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final Rect tabRect = tester.getRect(find.text('12'));
    expect(tabRect.top, greaterThanOrEqualTo(0));
    expect(tabRect.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('outer sheet scroll reaches the last chip', (
    WidgetTester tester,
  ) async {
    await _useView(tester, const Size(400, 800));
    await tester.pumpWidget(_sheetLike(_longLine, _midday));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // The last chip of the last hour, in tree order.
    final Finder lastChip = find.text('45', skipOffstage: false).last;
    await tester.scrollUntilVisible(lastChip, 500);
    await tester.pump();
    final Rect rect = tester.getRect(lastChip);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800));
    expect(tester.takeException(), isNull);
  });

  testWidgets('chips of one hour sit side by side', (
    WidgetTester tester,
  ) async {
    await _useView(tester, const Size(400, 800));
    await tester.pumpWidget(_sheetLike(_longLine, _midday));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // The first row carries 05:00, 05:15, 05:30 and 05:45; one chip per
    // line would stagger their vertical centers.
    final double dy = tester
        .getCenter(find.text('00', skipOffstage: false).first)
        .dy;
    for (final String minute in <String>['15', '30', '45']) {
      expect(
        tester.getCenter(find.text(minute, skipOffstage: false).first).dy,
        dy,
      );
    }
    expect(tester.takeException(), isNull);
  });
}
