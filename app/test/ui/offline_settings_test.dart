// Widget tests for the native-only offline map pack settings section.
// A fake controller replaces the real one: no HTTP, no path_provider, no
// timers. Every action is recorded so the button-to-controller mapping is
// checked without touching disk. See docs/ui/UI_SPEC.md 7.8.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/features/offline/offline_pack.dart';
import 'package:pontual/ui/design/theme/theme.dart';
import 'package:pontual/ui/features/settings/offline_pack_section.dart';

/// Controller double with a fixed initial snapshot and call counters.
class FakeOfflinePackController extends OfflinePackController {
  /// Creates a fake starting at [initialState].
  FakeOfflinePackController(this.initialState) : super();

  /// Snapshot returned by the overridden [build].
  final OfflinePackState initialState;

  /// Number of [refresh] calls.
  int refreshCalls = 0;

  /// Number of [start] calls.
  int startCalls = 0;

  /// Number of [cancel] calls.
  int cancelCalls = 0;

  /// Number of [delete] calls.
  int deleteCalls = 0;

  /// Snapshot emitted after a successful [start], if any.
  OfflinePackState? stateAfterStart;

  @override
  OfflinePackState build() => initialState;

  @override
  Future<void> refresh() async {
    refreshCalls += 1;
  }

  @override
  Future<void> start() async {
    startCalls += 1;
    if (stateAfterStart != null) {
      state = stateAfterStart!;
    }
  }

  @override
  void cancel() {
    cancelCalls += 1;
  }

  @override
  Future<void> delete() async {
    deleteCalls += 1;
    state = const OfflinePackState(status: OfflinePackStatus.idle);
  }
}

/// Pumps the section with [fake] installed as the pack provider.
Widget wrapSection(FakeOfflinePackController fake, {bool? isNative = true}) {
  return ProviderScope(
    overrides: <Override>[offlinePackProvider.overrideWith(() => fake)],
    child: MaterialApp(
      theme: pontualLightTheme(),
      home: Scaffold(body: OfflinePackSection(isNative: isNative)),
    ),
  );
}

/// True when any semantics node carries [label].
bool hasSemanticLabel(WidgetTester tester, String label) {
  return tester
      .widgetList<Semantics>(find.byType(Semantics))
      .any((Semantics node) => node.properties.label == label);
}

void main() {
  testWidgets('idle shows the size and Baixar, and tapping starts', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(),
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();

    expect(fake.refreshCalls, 1);
    expect(find.text(offlinePackSectionTitle), findsOneWidget);
    expect(find.text(offlinePackRowTitle), findsOneWidget);
    expect(find.textContaining(offlinePackSizeLabel), findsWidgets);
    expect(find.text('Baixar'), findsOneWidget);
    expect(hasSemanticLabel(tester, 'Baixar'), isTrue);

    await tester.tap(find.text('Baixar'));
    await tester.pump();
    expect(fake.startCalls, 1);
    expect(fake.cancelCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('downloading shows progress and Cancelar, and tapping cancels', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(
        status: OfflinePackStatus.downloading,
        bytesReceived: 10485760,
        totalBytes: 43618805,
      ),
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('10,0 MB de 41,6 MB'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
    expect(find.text('Baixar'), findsNothing);

    await tester.tap(find.text('Cancelar'));
    await tester.pump();
    expect(fake.cancelCalls, 1);
    expect(fake.startCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ready shows Excluir, and tapping deletes', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(
        status: OfflinePackStatus.ready,
        bytesReceived: 43618805,
        totalBytes: 43618805,
      ),
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();

    expect(find.text(offlinePackRowTitle), findsOneWidget);
    expect(find.text('Mapa offline pronto (41,6 MB)'), findsOneWidget);
    expect(
      find.text('O mapa 3D usará o arquivo na próxima vez que abrir.'),
      findsOneWidget,
    );
    expect(find.text('Excluir'), findsOneWidget);

    await tester.tap(find.text('Excluir'));
    await tester.pump();
    expect(fake.deleteCalls, 1);
    expect(find.text('Baixar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a completed download notes the next 3D map open', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(),
    );
    fake.stateAfterStart = const OfflinePackState(
      status: OfflinePackStatus.ready,
      bytesReceived: 43618805,
      totalBytes: 43618805,
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();
    await tester.tap(find.text('Baixar'));
    await tester.pump();

    expect(fake.startCalls, 1);
    expect(
      find.text('O mapa 3D usará o arquivo na próxima vez que abrir.'),
      findsOneWidget,
    );
    expect(find.text('Mapa offline pronto (41,6 MB)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('error shows the message, retry and delete', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(
        status: OfflinePackStatus.error,
        errorMessage: 'Falha de conexão',
      ),
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();

    expect(find.text('Falha de conexão'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(find.text('Excluir'), findsOneWidget);
    expect(hasSemanticLabel(tester, 'Tentar novamente'), isTrue);

    await tester.tap(find.text('Tentar novamente'));
    await tester.pump();
    expect(fake.startCalls, 1);
    expect(fake.deleteCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the section renders nothing when the platform is not native', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(),
    );
    await tester.pumpWidget(wrapSection(fake, isNative: false));
    await tester.pump();

    expect(find.byType(OfflinePackSection), findsOneWidget);
    expect(find.text(offlinePackSectionTitle), findsNothing);
    expect(find.text('Baixar'), findsNothing);
    expect(fake.refreshCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsupported platform renders nothing after one refresh', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(status: OfflinePackStatus.unsupported),
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();

    expect(find.text(offlinePackSectionTitle), findsNothing);
    expect(fake.refreshCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('downloading shows the served total, not the estimate', (
    WidgetTester tester,
  ) async {
    // A fresh deploy rebuilds the archive, so the served size moves.
    // 46137344 bytes formats to 44,0 MB.
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(
        status: OfflinePackStatus.downloading,
        bytesReceived: 10485760,
        totalBytes: 46137344,
      ),
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();
    expect(find.text('10,0 MB de 44,0 MB'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ready shows the served total, not the estimate', (
    WidgetTester tester,
  ) async {
    final FakeOfflinePackController fake = FakeOfflinePackController(
      const OfflinePackState(
        status: OfflinePackStatus.ready,
        bytesReceived: 46137344,
        totalBytes: 46137344,
      ),
    );
    await tester.pumpWidget(wrapSection(fake));
    await tester.pump();
    expect(find.text('Mapa offline pronto (44,0 MB)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
