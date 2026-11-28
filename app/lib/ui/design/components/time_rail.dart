// TimeRail: timetable layout with an hour label column and wrapping minute
// chips. Past minutes are dimmed by colour alpha, never by the Opacity
// widget. The next departure is highlighted with the primary fill. The rail
// never scrolls on its own: it is a Column of naturally sized hour rows so
// the parent scroll view owns every drag and every row stays reachable.
// See docs/ui/UI_SPEC.md 7.6.
import 'package:material_ui/material_ui.dart';
import 'package:pontual/ui/design/components/pressable.dart';
import 'package:pontual/ui/design/theme/context.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/design/tokens/colors.dart';
import 'package:pontual/ui/design/tokens/text.dart';

/// One hour of the timetable.
@immutable
class TimeRailHour {
  /// Creates the row.
  const TimeRailHour({required this.hour, required this.minutes});

  /// Hour label, for example "05".
  final String hour;

  /// Minute parts of this hour, for example "40" for 06:40. The chip
  /// rebuilds the full value as "$hour:$minute", so full "HH:mm" strings
  /// must never be passed here. D-U26.
  final List<String> minutes;
}

/// Timetable rail.
class TimeRail extends StatelessWidget {
  /// Creates the rail.
  const TimeRail({
    required this.hours,
    this.nextHour,
    this.nextMinute,
    this.nowMinutes,
    this.onSelect,
    this.scrollController,
    super.key,
  });

  /// Hours present in the data, in order.
  final List<TimeRailHour> hours;

  /// Hour of the next departure.
  final String? nextHour;

  /// Minute of the next departure.
  final String? nextMinute;

  /// Minutes since midnight, used to dim past chips.
  final int? nowMinutes;

  /// Called when a minute chip is tapped.
  final ValueChanged<String>? onSelect;

  /// Optional external scroll controller, for auto-scrolling to the next
  /// departure. Deprecated and ignored: the rail no longer scrolls on its
  /// own, the parent scroll view owns every drag. Kept so existing callers
  /// keep compiling while units migrate.
  @Deprecated('TimeRail no longer scrolls; remove the controller.')
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // A plain column: no ListView, no itemExtent, no fixed height. Rows
    // with several chips wrap onto extra lines instead of clipping, and
    // drags always reach the parent scrollable (the line sheet or the
    // tab list). Shrinks to its content so an embedding Column or ListView
    // never needs an explicit height.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int index = 0; index < hours.length; index++)
          Padding(
            padding: EdgeInsets.only(
              bottom: index == hours.length - 1 ? 0 : Space.x2,
            ),
            child: _HourRow(
              row: hours[index],
              isNext: hours[index].hour == nextHour,
              nextMinute: nextMinute,
              nowMinutes: nowMinutes,
              onTap: onSelect,
              colors: colors,
            ),
          ),
      ],
    );
  }
}

/// One naturally sized hour row of the rail.
class _HourRow extends StatelessWidget {
  /// Creates the row.
  const _HourRow({
    required this.row,
    required this.isNext,
    required this.nextMinute,
    required this.nowMinutes,
    required this.onTap,
    required this.colors,
  });

  /// Hour data of the row.
  final TimeRailHour row;

  /// Whether this hour holds the next departure.
  final bool isNext;

  /// Minute of the next departure.
  final String? nextMinute;

  /// Minutes since midnight, used to dim past chips.
  final int? nowMinutes;

  /// Called when a minute chip is tapped.
  final ValueChanged<String>? onTap;

  /// Token set.
  final PontualColors colors;

  @override
  Widget build(BuildContext context) {
    // Natural height: the Wrap grows onto extra lines on narrow screens
    // instead of clipping at a fixed extent. The hour label stays pinned
    // to the first chip line.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: Space.x8,
          child: Padding(
            padding: const EdgeInsets.only(top: Space.x2),
            child: Text(
              row.hour,
              style: context.text.title.copyWith(
                fontSize: 18,
                color: isNext ? colors.ink : colors.inkSubtle,
              ),
            ),
          ),
        ),
        const SizedBox(width: Space.x3),
        Expanded(
          child: Wrap(
            spacing: Space.x2,
            runSpacing: Space.x2,
            children: <Widget>[
              for (final String minute in row.minutes)
                _MinuteChip(
                  minute: minute,
                  hour: row.hour,
                  nowMinutes: nowMinutes,
                  highlight: isNext && minute == nextMinute,
                  onTap: onTap,
                  colors: colors,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One minute chip.
class _MinuteChip extends StatelessWidget {
  const _MinuteChip({
    required this.minute,
    required this.hour,
    required this.nowMinutes,
    required this.highlight,
    required this.onTap,
    required this.colors,
  });

  /// Two-digit minute.
  final String minute;

  /// Two-digit hour of the chip.
  final String hour;

  /// Minutes since midnight, null when unknown.
  final int? nowMinutes;

  /// Whether this is the next departure.
  final bool highlight;

  /// Called on tap.
  final ValueChanged<String>? onTap;

  /// Token set.
  final PontualColors colors;

  @override
  Widget build(BuildContext context) {
    final String value = '$hour:$minute';
    final int? minutes = nowMinutes;
    final bool past = minutes != null && _minutesOf(value) <= minutes;
    final Color fill = highlight ? colors.primary : colors.surfaceSunken;
    final Color label = highlight
        ? colors.onPrimary
        : past
        ? colors.inkSubtle.withValues(alpha: 0.55)
        : colors.ink;
    return Pressable(
      onTap: onTap == null ? null : () => onTap!(value),
      semanticLabel: value,
      borderRadius: Radii.pill,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36, minWidth: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: Space.x3),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Text(minute, style: PontualText.label.copyWith(color: label)),
      ),
    );
  }
}

/// Minutes since midnight of an HH:mm string.
int _minutesOf(String hhmm) {
  final List<String> parts = hhmm.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}
