// Widget/provider tests for the opt-in 3D map mode. The platform view is
// never mounted here.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/features/map3d/map_mode.dart';
import 'package:pontual/ui/features/map3d/map_mode_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('default is flat', () {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(mapModeProvider), MapMode.flat);
  });

  test('persists and restores the mode', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      mapModeKey: MapMode.threeD.name,
    });
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(mapModeProvider.notifier).ready;
    expect(container.read(mapModeProvider), MapMode.threeD);

    await container.read(mapModeProvider.notifier).set(MapMode.flat);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(mapModeKey), MapMode.flat.name);
    expect(container.read(mapModeProvider), MapMode.flat);
  });

  test('set during hydration is not overwritten by a stored value', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      mapModeKey: MapMode.threeD.name,
    });
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(mapModeProvider.notifier).set(MapMode.flat);
    await container.read(mapModeProvider.notifier).ready;
    expect(container.read(mapModeProvider), MapMode.flat);
  });

  testWidgets('switch updates the provider and exposes pt-BR semantics', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: MapModeSwitch())),
      ),
    );
    await tester.pump();
    expect(find.text('2D'), findsOneWidget);
    expect(find.text('3D'), findsOneWidget);
    expect(find.bySemanticsLabel('Modo do mapa'), findsOneWidget);

    await tester.tap(find.text('3D'));
    await tester.pump();
    expect(container.read(mapModeProvider), MapMode.threeD);
  });
}
