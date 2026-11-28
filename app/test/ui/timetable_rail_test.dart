// Regression for the line-sheet timetable scroll: the hour rail is a
// non-scrolling column inside the parent scroll view, so the outer sheet
// scrolls through every hour row and the last time stays reachable.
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

/// Wednesday wall clock before the first departure, so the hero never hides
/// the last hour row. UTC 07:00 is 04:00 in Sao Mateus (UTC-3).
final DateTime _earlyMorning = DateTime.utc(2026, 10, 14, 7);

/// Sheet-like embedding: the tab without its own scrollable inside the
/// outer list, as LineSheet does.
Widget _sheetLike(StaticLine line) {
  return MaterialApp(
    home: Scaffold(
      body: ListView(
        children: <Widget>[
          TimetableTab(line: line, now: _earlyMorning, scrollable: false),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('rail has no nested scrollable of its own', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_sheetLike(_longLine));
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

  testWidgets('outer sheet scroll reaches the last hour row', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      return tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(_sheetLike(_longLine));
    await tester.pump();
    // The last hour row starts offstage in a small viewport.
    expect(find.text('23'), findsWidgets);
    await tester.scrollUntilVisible(find.text('23').last, 400);
    await tester.pump();
    final Rect rect = tester.getRect(find.text('23').last);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800));
    // The wrapped minute chips of the last hour render instead of
    // clipping at a fixed row extent.
    expect(find.text('45', skipOffstage: false), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
