// TimeRail: timetable layout with an hour label column and wrapping minute
// chips. Past minutes are dimmed by colour alpha, never by the Opacity
// widget. The next departure is highlighted with the primary fill. The rail
// never scrolls on its own: it is a Column of naturally sized hour rows so
// the parent scroll view owns every drag and every row stays reachable.
// The next-hour row reveals itself once per selection via the nearest
// ancestor scrollable. See docs/ui/UI_SPEC.md 7.6.
import 'dart:async';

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
class TimeRail extends StatefulWidget {
  /// Creates the rail.
  const TimeRail({
    required this.hours,
    this.nextHour,
    this.nextMinute,
    this.nowMinutes,
    this.onSelect,
    this.revealNext = true,
    this.onRevealed,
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

  /// Whether the next-hour row reveals itself in the nearest ancestor
  /// scrollable after layout. The parent passes false once the reveal ran
  /// and true again after a day/origin change.
  final bool revealNext;

  /// Called after the reveal was attempted, so the parent can stop asking.
  final VoidCallback? onRevealed;

  @override
  State<TimeRail> createState() => _TimeRailState();
}

class _TimeRailState extends State<TimeRail> {
  /// Key of the next-hour row. The rail owns no scrollable: the key only
  /// locates the row for [Scrollable.ensureVisible], which scrolls the
  /// nearest ancestor list (the tab list or the line sheet list).
  final GlobalKey _nextKey = GlobalKey();

  /// A reveal already queued for this request, so parent rebuilds before
  /// the frame runs cannot queue it twice.
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleReveal();
  }

  @override
  void didUpdateWidget(TimeRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revealNext &&
        (!oldWidget.revealNext || widget.nextHour != oldWidget.nextHour)) {
      _scheduleReveal();
    }
  }

  /// Brings the next-hour row near the top third of the nearest scrollable,
  /// once per parent request. Rows already near the top need no scroll;
  /// reduced motion jumps instead of animating.
  void _scheduleReveal() {
    if (!widget.revealNext || _scheduled) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !widget.revealNext) {
        return;
      }
      _reveal();
    });
  }

  /// Runs the queued reveal.
  void _reveal() {
    final String? next = widget.nextHour;
    final int index = next == null
        ? -1
        : widget.hours.indexWhere((TimeRailHour h) => h.hour == next);
    if (index >= 2) {
      final BuildContext? row = _nextKey.currentContext;
      if (row != null) {
        final Future<void> done;
        if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
          done = Scrollable.ensureVisible(row, alignment: 0.33);
        } else {
          done = Scrollable.ensureVisible(
            row,
            alignment: 0.33,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        }
        unawaited(
          done.then((_) {
            if (mounted) {
              widget.onRevealed?.call();
            }
          }),
        );
        return;
      }
    }
    widget.onRevealed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // A plain column: no ListView, no item extent, no fixed height. Rows
    // with several chips wrap onto extra lines instead of clipping, and
    // drags always reach the parent scrollable (the line sheet or the
    // tab list). Shrinks to its content so an embedding Column or ListView
    // never needs an explicit height.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int index = 0; index < widget.hours.length; index++)
          Padding(
            padding: EdgeInsets.only(
              bottom: index == widget.hours.length - 1 ? 0 : Space.x2,
            ),
            child: _HourRow(
              key: widget.hours[index].hour == widget.nextHour
                  ? _nextKey
                  : null,
              row: widget.hours[index],
              isNext: widget.hours[index].hour == widget.nextHour,
              nextMinute: widget.nextMinute,
              nowMinutes: widget.nowMinutes,
              onTap: widget.onSelect,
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
    super.key,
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
        padding: const EdgeInsets.symmetric(horizontal: Space.x3),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        // No alignment here: an aligned container stretches to the full
        // Wrap run and stacks one chip per line. The Center sizes to its
        // content so chips of one hour sit side by side.
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(minute, style: PontualText.label.copyWith(color: label)),
        ),
      ),
    );
  }
}

/// Minutes since midnight of an HH:mm string.
int _minutesOf(String hhmm) {
  final List<String> parts = hhmm.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}
