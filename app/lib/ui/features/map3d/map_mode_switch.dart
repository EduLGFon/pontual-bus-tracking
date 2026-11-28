// Small accessible control to flip between 2D and 3D map modes.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pontual/features/map3d/map_mode.dart';

/// A 48 dp control that flips the map mode. Labels are pt-BR.
class MapModeSwitch extends ConsumerWidget {
  /// Creates the switch.
  const MapModeSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MapMode mode = ref.watch(mapModeProvider);
    return Semantics(
      label: 'Modo do mapa',
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _ModeButton(
              label: '2D',
              selected: mode == MapMode.flat,
              onTap: () => ref.read(mapModeProvider.notifier).set(MapMode.flat),
            ),
            _ModeButton(
              label: '3D',
              selected: mode == MapMode.threeD,
              onTap: () =>
                  ref.read(mapModeProvider.notifier).set(MapMode.threeD),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: SizedBox(
        width: 48,
        height: 48,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: EdgeInsets.zero,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}
