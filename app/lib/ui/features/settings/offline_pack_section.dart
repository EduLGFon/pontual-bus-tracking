// Native-only settings section for the optional offline 3D map pack.
// The controller owns the only active HTTP stream; this widget just renders
// its state and forwards taps. Web and unsupported platforms render nothing.
// Strings live here because the shared strings file is owned elsewhere.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pontual/features/offline/offline_pack.dart';
import 'package:pontual/ui/design/theme/context.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/features/settings/settings_section.dart';

/// Section title in pt-BR.
const String offlinePackSectionTitle = 'Mapa offline';

/// Known archive size in MiB, formatted for pt-BR.
const String offlinePackSizeLabel = '41,6 MB';

const String _idleDescription =
    'Mapa 3D disponível para baixar ($offlinePackSizeLabel). '
    'Pode usar dados móveis.';
const String _downloadAction = 'Baixar';
const String _cancelAction = 'Cancelar';
const String _deleteAction = 'Excluir';
const String _retryAction = 'Tentar novamente';
const String _readyLabel = 'Mapa offline pronto ($offlinePackSizeLabel)';
const String _nextOpenNote =
    'O mapa 3D usará o arquivo na próxima vez que abrir.';
const String _downloadingTitle = 'Baixando mapa 3D';
const String _errorTitle = 'Falha no download';
const String _genericError = 'Não foi possível baixar o mapa offline.';

/// Settings section for the native offline pack. [isNative] is injectable so
/// the web path can be tested without changing [kIsWeb].
class OfflinePackSection extends ConsumerStatefulWidget {
  /// Creates the section. Defaults to native on non-web builds.
  const OfflinePackSection({this.isNative, super.key});

  /// Platform flag; `null` means `!kIsWeb`.
  final bool? isNative;

  @override
  ConsumerState<OfflinePackSection> createState() => _OfflinePackSectionState();
}

class _OfflinePackSectionState extends ConsumerState<OfflinePackSection> {
  bool get _isNative => widget.isNative ?? !kIsWeb;

  @override
  void initState() {
    super.initState();
    if (_isNative) {
      // One disk check on mount. No timer, polling or background work.
      unawaited(ref.read(offlinePackProvider.notifier).refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isNative) {
      return const SizedBox.shrink();
    }
    final OfflinePackState state = ref.watch(offlinePackProvider);
    if (state.status == OfflinePackStatus.unsupported) {
      return const SizedBox.shrink();
    }
    return SettingsSection(
      title: offlinePackSectionTitle,
      footer: state.status == OfflinePackStatus.ready ? _nextOpenNote : null,
      children: <Widget>[
        _PackRow(
          state: state,
          onStart: () =>
              unawaited(ref.read(offlinePackProvider.notifier).start()),
          onCancel: () => ref.read(offlinePackProvider.notifier).cancel(),
          onDelete: () =>
              unawaited(ref.read(offlinePackProvider.notifier).delete()),
        ),
      ],
    );
  }
}

/// Bytes in MiB, one decimal, pt-BR separator.
String _formatMb(int bytes) {
  final String value = (bytes / (1024 * 1024)).toStringAsFixed(1);
  return '${value.replaceFirst('.', ',')} MB';
}

/// One state-driven row: textual status, progress when active, and at least
/// one 48 dp action. Every status has a text label, never colour alone.
class _PackRow extends StatelessWidget {
  const _PackRow({
    required this.state,
    required this.onStart,
    required this.onCancel,
    required this.onDelete,
  });

  final OfflinePackState state;
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  String get _description {
    return switch (state.status) {
      OfflinePackStatus.idle => _idleDescription,
      OfflinePackStatus.downloading =>
        '${_formatMb(state.bytesReceived)} de $offlinePackSizeLabel',
      OfflinePackStatus.ready => _readyLabel,
      OfflinePackStatus.error =>
        state.errorMessage?.isNotEmpty == true
            ? state.errorMessage!
            : _genericError,
      OfflinePackStatus.unsupported => '',
    };
  }

  String get _semanticLabel {
    return switch (state.status) {
      OfflinePackStatus.idle =>
        '$offlinePackSectionTitle, $offlinePackSizeLabel, $_downloadAction',
      OfflinePackStatus.downloading => '$_downloadingTitle, $_description',
      OfflinePackStatus.ready => _readyLabel,
      OfflinePackStatus.error => '$_errorTitle, $_description',
      OfflinePackStatus.unsupported => '',
    };
  }

  String get _title {
    return switch (state.status) {
      OfflinePackStatus.idle => offlinePackSectionTitle,
      OfflinePackStatus.downloading => _downloadingTitle,
      OfflinePackStatus.ready => 'Mapa 3D salvo',
      OfflinePackStatus.error => _errorTitle,
      OfflinePackStatus.unsupported => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bool isError = state.status == OfflinePackStatus.error;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              label: _semanticLabel,
              excludeSemantics: true,
              liveRegion: true,
              child: Row(
                children: <Widget>[
                  Icon(
                    isError ? Icons.error_outline_rounded : Icons.map_outlined,
                    size: 20,
                    color: isError ? colors.dangerText : colors.inkMuted,
                  ),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(_title, style: context.text.body),
                        const SizedBox(height: Space.x1),
                        Text(
                          _description,
                          style: context.text.caption.copyWith(
                            color: isError
                                ? colors.dangerText
                                : colors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (state.status == OfflinePackStatus.downloading) ...<Widget>[
              const SizedBox(height: Space.x2),
              Semantics(
                label: 'Progresso: $_description',
                child: ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: state.progress,
                    minHeight: 4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: Space.x2),
            Wrap(
              spacing: Space.x2,
              runSpacing: Space.x2,
              alignment: WrapAlignment.end,
              children: _actions,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> get _actions {
    return switch (state.status) {
      OfflinePackStatus.idle => <Widget>[
        _actionButton(_downloadAction, primary: true, onTap: onStart),
      ],
      OfflinePackStatus.downloading => <Widget>[
        _actionButton(_cancelAction, onTap: onCancel),
      ],
      OfflinePackStatus.ready => <Widget>[
        _actionButton(_deleteAction, onTap: onDelete),
      ],
      OfflinePackStatus.error => <Widget>[
        _actionButton(_retryAction, primary: true, onTap: onStart),
        _actionButton(_deleteAction, onTap: onDelete),
      ],
      OfflinePackStatus.unsupported => const <Widget>[],
    };
  }
}

/// A 48 dp action button with an explicit pt-BR semantics label.
Widget _actionButton(
  String label, {
  bool primary = false,
  required VoidCallback onTap,
}) {
  const ButtonStyle style = ButtonStyle(
    minimumSize: WidgetStatePropertyAll<Size>(Size(96, Sizes.buttonCompact)),
  );
  final Widget button = primary
      ? FilledButton(onPressed: onTap, style: style, child: Text(label))
      : OutlinedButton(onPressed: onTap, style: style, child: Text(label));
  return Semantics(
    button: true,
    label: label,
    child: ExcludeSemantics(child: button),
  );
}
