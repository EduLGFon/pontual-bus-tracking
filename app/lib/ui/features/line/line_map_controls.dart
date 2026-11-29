// Controls drawn over the line map: the back button, the recenter button,
// the always visible OSM attribution chip and the one top-right rail that
// holds every other overlay. Kept apart from the map layer so both stay
// small. Every control owns its own Positioned with explicit edges: the
// circle button never positions itself, so the recenter control cannot end
// up stacked over the back button. The rail owns the top-right column, so
// the mode switch, the attribution chips and the tilt button can never
// overlap.
// See docs/ui/UI_SPEC.md 7.5.
import 'package:material_ui/material_ui.dart';
import 'package:pontual/ui/design/theme/context.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/design/tokens/text.dart';
import 'package:pontual/ui/strings/ui_strings.dart';
import 'package:url_launcher/url_launcher.dart';

/// OSM copyright page opened from the attribution chip.
const String osmCopyrightUrl = 'https://www.openstreetmap.org/copyright';

/// Diameter of the circular map buttons, in dp. Also the height the dark
/// mode toggle clears below the back button.
const double mapCircleButtonSize = 44;

/// 44 dp circular back control over the map, top-left.
class MapBackButton extends StatelessWidget {
  /// Creates the button.
  const MapBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The compact map draws full-bleed under the status bar, so the top
    // edge clears the system inset on top of the usual margin.
    final double top = Space.x3 + MediaQuery.paddingOf(context).top;
    return Positioned(
      top: top,
      left: Space.x3,
      child: MapCircleButton(
        icon: Icons.arrow_back_rounded,
        semanticLabel: UiStrings.back,
        fill: colors.surface,
        border: colors.line,
        onTap: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

/// The one top-right overlay rail: OSM chip, buildings credit, mode switch
/// and tilt, in that order, end aligned with 8 dp gaps inside the safe area.
/// The OSM chip is always a rail child, so the attribution can never be
/// covered by another control.
class MapTopRightRail extends StatelessWidget {
  /// Creates the rail.
  const MapTopRightRail({
    this.modeSwitch,
    this.buildingsCredit,
    this.tilt,
    super.key,
  });

  /// 2D/3D switch, when the host screen supplies one.
  final Widget? modeSwitch;

  /// Buildings credit, 3D only.
  final Widget? buildingsCredit;

  /// Tilt control, 3D only and only when the camera rules allow it.
  final Widget? tilt;

  @override
  Widget build(BuildContext context) {
    final List<Widget> items = <Widget>[
      const MapAttributionChip(),
      ?buildingsCredit,
      ?modeSwitch,
      ?tilt,
    ];
    return Positioned(
      // The compact map draws full-bleed under the status bar, so the rail
      // clears the system inset on top of the usual margin. Both horizontal
      // edges are set on purpose: it bounds the column, so a long label
      // wraps instead of running off screen. The column itself is inert, so
      // the free width does not swallow map taps.
      top: Space.x2 + MediaQuery.paddingOf(context).top,
      left: Space.x2,
      right: Space.x2,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (int i = 0; i < items.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: Space.x2),
            items[i],
          ],
        ],
      ),
    );
  }
}

/// Attribution chip, always visible, 12 sp on a surface pill. Placed by
/// [MapTopRightRail]; it never positions itself, so it cannot overlap a
/// sibling. Grows in height instead of clipping when the text scales up.
class MapAttributionChip extends StatelessWidget {
  /// Creates the chip.
  const MapAttributionChip({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The gesture stays outside the semantics so the tap action and the
    // link flag land on one node, with the label announced once.
    return GestureDetector(
      onTap: _openCopyright,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        link: true,
        label: UiStrings.attribution,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            // Token colour, never a literal: surface at 85 percent alpha.
            color: colors.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(Radii.pill),
            border: Border.all(color: colors.line),
          ),
          // A minimum, never a fixed height: at 2x text the pill grows and
          // the label wraps instead of clipping. The centred child keeps
          // the pill as narrow as its label, so it cannot fill the rail.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 28),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x3,
                vertical: Space.x1,
              ),
              child: Center(
                widthFactor: 1,
                child: Text(
                  UiStrings.attribution,
                  style: PontualText.caption.copyWith(
                    fontSize: 12,
                    color: colors.inkMuted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Opens the OSM copyright page in the system browser.
  Future<void> _openCopyright() async {
    final Uri uri = Uri.parse(osmCopyrightUrl);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

/// Dark map toggle, directly under the back button on both map modes. It
/// stays top-left so the top-right rail keeps its single column.
class MapDarkModeToggle extends StatelessWidget {
  /// Creates the toggle.
  const MapDarkModeToggle({required this.dark, required this.onTap, super.key});

  /// Whether the map currently uses the dark tile style.
  final bool dark;

  /// Flips the tile style.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Clears the back button and its margin, so the two circles never
    // touch even with the status bar inset applied.
    final double top =
        Space.x3 + MediaQuery.paddingOf(context).top + mapCircleButtonSize;
    return Positioned(
      top: top + Space.x2,
      left: Space.x3,
      child: MapCircleButton(
        icon: dark ? Icons.light_mode : Icons.dark_mode,
        semanticLabel: dark ? 'Mapa claro' : 'Mapa escuro',
        fill: colors.surface,
        border: colors.line,
        onTap: onTap,
      ),
    );
  }
}

/// Locate controls, shown only after the user pans away. One Positioned
/// column, anchored above the bottom sheet through [bottomPadding], so the
/// sheet never hides it: the viewer button on top, the nearest-bus button
/// below it.
class MapLocateControls extends StatelessWidget {
  /// Creates the controls.
  const MapLocateControls({
    required this.onLocateViewer,
    required this.onLocateBus,
    this.bottomPadding = Space.x3,
    super.key,
  });

  /// Centres the viewer dot.
  final VoidCallback onLocateViewer;

  /// Centres the bus closest to the viewer.
  final VoidCallback onLocateBus;

  /// Distance from the bottom of the map, clearing the sheet or the dock.
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Positioned(
      right: Space.x3,
      bottom: bottomPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          MapCircleButton(
            icon: Icons.my_location_rounded,
            semanticLabel: UiStrings.myLocation,
            fill: colors.surface,
            border: colors.line,
            onTap: onLocateViewer,
            iconSize: 20,
          ),
          const SizedBox(height: Space.x2),
          MapCircleButton(
            icon: Icons.directions_bus_rounded,
            semanticLabel: UiStrings.nearestBus,
            fill: colors.surface,
            border: colors.line,
            onTap: onLocateBus,
            iconSize: 20,
          ),
        ],
      ),
    );
  }
}

/// Circular map control with a hairline border and a token fill. Never
/// positions itself: the caller places it, so two controls can never share
/// one corner by accident.
class MapCircleButton extends StatelessWidget {
  /// Creates the button.
  const MapCircleButton({
    required this.icon,
    required this.semanticLabel,
    required this.fill,
    required this.border,
    required this.onTap,
    this.iconSize = 22,
    super.key,
  });

  /// Icon drawn in the middle.
  final IconData icon;

  /// Screen-reader label, also used as the web tooltip.
  final String semanticLabel;

  /// Fill colour, from the token set.
  final Color fill;

  /// Hairline colour, from the token set.
  final Color border;

  /// Called on tap.
  final VoidCallback onTap;

  /// Icon size in dp.
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: semanticLabel,
      child: Semantics(
        label: semanticLabel,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: mapCircleButtonSize,
            height: mapCircleButtonSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: Border.all(color: border),
            ),
            child: Icon(icon, size: iconSize, color: context.colors.ink),
          ),
        ),
      ),
    );
  }
}
