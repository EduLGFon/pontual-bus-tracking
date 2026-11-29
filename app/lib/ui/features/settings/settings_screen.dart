// Settings screen of the new UI: appearance (theme, data saver, reduce
// animations), the sharing and privacy entries, the quiet install item the
// browser offers, and the version footer. No network calls: the theme and
// the toggles are local, the timetable date comes from the bundle.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pontual/app/providers.dart';
import 'package:pontual/data/config/remote_config.dart';
import 'package:pontual/domain/trip/trip_state.dart';
import 'package:pontual/features/trip/trip_controller.dart';
import 'package:pontual/platform/web/install_hint.dart';
import 'package:pontual/platform/web/android_app_download.dart';
import 'package:pontual/ui/adapters/alerts_store.dart';
import 'package:pontual/ui/adapters/local_stores.dart';
import 'package:pontual/ui/design/adapters/theme_bridge.dart';
import 'package:pontual/ui/design/components/live_dot.dart';
import 'package:pontual/ui/design/components/pontual_sheet.dart';
import 'package:pontual/ui/design/components/segmented.dart';
import 'package:pontual/ui/design/components/surface_card.dart';
import 'package:pontual/ui/design/theme/context.dart';
import 'package:pontual/ui/design/tokens/motion.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/features/home/home_providers.dart';
import 'package:pontual/ui/features/home/shortcut_sheet.dart';
import 'package:pontual/ui/features/lines/favorites_store_bridge.dart';
import 'package:pontual/ui/features/settings/android_app_download_row.dart';
import 'package:pontual/ui/features/settings/offline_pack_section.dart';
import 'package:pontual/ui/features/settings/settings_section.dart';
import 'package:pontual/ui/models/certainty.dart';
import 'package:pontual/ui/shell/toast_host.dart';
import 'package:pontual/ui/shell/trip_host.dart';
import 'package:pontual/ui/strings/ui_strings.dart';
import 'package:pontual/ui/util/platform.dart';

/// Settings screen. Every visible label comes from the strings file.
class SettingsScreen extends ConsumerWidget {
  /// Creates the settings screen.
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode = ref.watch(themeHostProvider);
    final UiSettings settings = ref.watch(settingsProvider);
    final AsyncValue<String> date = ref.watch(timetableDateProvider);
    return Scaffold(
      backgroundColor: context.colors.bg,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            marginFor(context),
            Space.x4,
            marginFor(context),
            // No dock on this branch: the clearance covers the
            // navigation bar only.
            Sizes.navBar + Space.x4,
          ),
          children: <Widget>[
            const _SharingBanner(),
            Text(UiStrings.settingsTitle, style: context.text.title),
            SettingsSection(
              title: UiStrings.sectionAppearance,
              topSpacing: Space.x4,
              children: <Widget>[
                Text(UiStrings.theme, style: context.text.label),
                const SizedBox(height: Space.x2),
                Segmented(
                  segments: const <Segment>[
                    Segment(
                      value: 'system',
                      label: UiStrings.themeSystem,
                      icon: Icons.brightness_auto_rounded,
                    ),
                    Segment(
                      value: 'light',
                      label: UiStrings.themeLight,
                      icon: Icons.light_mode_rounded,
                    ),
                    Segment(
                      value: 'dark',
                      label: UiStrings.themeDark,
                      icon: Icons.dark_mode_rounded,
                    ),
                  ],
                  value: _themeValue(mode),
                  onChanged: (String value) =>
                      ref.read(themeHostProvider.notifier).set(_modeOf(value)),
                ),
                const SizedBox(height: Space.x2),
                SettingsTile.toggle(
                  title: UiStrings.reduceMotion,
                  description: UiStrings.reduceMotionHint,
                  value: AppMotion.reduced(context, settings.reduceMotionMode),
                  onChanged: (bool value) => ref
                      .read(settingsProvider.notifier)
                      .setReduceMotion(value),
                ),
              ],
            ),
            SettingsSection(
              title: UiStrings.sectionData,
              children: <Widget>[
                SettingsTile.toggle(
                  title: UiStrings.dataSaver,
                  description: UiStrings.dataSaverHint,
                  value: settings.dataSaver,
                  onChanged: (bool value) =>
                      ref.read(settingsProvider.notifier).setDataSaver(value),
                ),
                SettingsTile.toggle(
                  title: UiStrings.diagnosticsOptIn,
                  description: UiStrings.diagnosticsOptInHint,
                  value: settings.diagnosticsOptIn,
                  onChanged: (bool value) => ref
                      .read(settingsProvider.notifier)
                      .setDiagnosticsOptIn(value),
                ),
                SettingsTile.chevron(
                  icon: Icons.cleaning_services_outlined,
                  title: UiStrings.clearLocalData,
                  description: UiStrings.clearLocalDataHint,
                  onTap: () => _clearLocalData(context, ref),
                ),
              ],
            ),
            SettingsSection(
              title: UiStrings.sectionPrivacyHelp,
              subtitle: UiStrings.privacySummary,
              children: <Widget>[
                SettingsTile.chevron(
                  icon: Icons.privacy_tip_outlined,
                  title: UiStrings.privacyData,
                  onTap: () => context.push('/privacy'),
                ),
                SettingsTile.chevron(
                  icon: Icons.help_outline_rounded,
                  title: UiStrings.howSharing,
                  onTap: () => _infoSheet(
                    context,
                    title: UiStrings.howSharing,
                    lines: const <String>[
                      UiStrings.consentBulletPurpose,
                      UiStrings.consentBulletNoIdentity,
                      UiStrings.consentBulletDeleted,
                      UiStrings.consentBulletOthers,
                      UiStrings.consentBulletControl,
                    ],
                  ),
                ),
                if (PlatformInfo.isAndroid)
                  SettingsTile.chevron(
                    icon: Icons.battery_saver_rounded,
                    title: UiStrings.batteryTips,
                    onTap: () => _infoSheet(
                      context,
                      title: UiStrings.batteryTips,
                      lines: const <String>[UiStrings.batteryTip],
                    ),
                  ),
              ],
            ),
            // Native-only: renders nothing on web and on unsupported
            // platforms. The controller refreshes once when it mounts.
            // Kept below Privacy so that section stays above the fold.
            const OfflinePackSection(),
            SettingsSection(
              title: UiStrings.sectionAbout,
              children: <Widget>[
                if (PlatformInfo.isWeb) const AndroidAppDownloadRow(),
                SettingsTile.chevron(
                  icon: Icons.info_outline_rounded,
                  title: UiStrings.about,
                  onTap: () => context.push('/about'),
                ),
              ],
            ),
            const InstallHintSlot(),
            const AndroidAppDownloadSlot(),
            const SizedBox(height: Space.x4),
            Text(
              'Pontual $appVersion'
              ' · ${UiStrings.timetablesUpdatedPrefix}${date.value ?? '-'}',
              style: context.text.caption,
            ),
            const SizedBox(height: Space.x6),
          ],
        ),
      ),
    );
  }

  /// Query value of a theme mode, matching the segment values above.
  String _themeValue(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.system => 'system',
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
    };
  }

  /// Theme mode of a segment value.
  ThemeMode _modeOf(String value) {
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  /// Clears disposable local data after confirmation. Keeps the settings
  /// and never touches the live trip: the sharing banner stays whatever
  /// it was. Offline-safe: prefs only, no network call.
  Future<void> _clearLocalData(BuildContext context, WidgetRef ref) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: context.colors.surface,
        title: Text(UiStrings.clearLocalDataTitle, style: context.text.title),
        content: Text(UiStrings.clearLocalDataBody, style: context.text.body),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(UiStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(UiStrings.clearLocalDataConfirm),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) {
      return;
    }
    try {
      await clearLocalData();
    } on Object {
      if (!context.mounted) {
        return;
      }
      ref.read(toastControllerProvider.notifier).show(UiStrings.genericError);
      return;
    }
    ref.invalidate(shortcutsProvider);
    ref.invalidate(homeRecentsProvider);
    ref.invalidate(favoritesProvider);
    ref.invalidate(alertsProvider);
    if (!context.mounted) {
      return;
    }
    ref.read(toastControllerProvider.notifier).show(UiStrings.localDataCleared);
  }

  /// Opens a short explanation sheet with one line per bullet.
  void _infoSheet(
    BuildContext context, {
    required String title,
    required List<String> lines,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Root navigator so the sheet slides above the shell dock pill. D-U26.
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (BuildContext context) => PontualSheet(
        title: title,
        scrollable: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final String line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.x3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: context.colors.liveText,
                    ),
                    const SizedBox(width: Space.x2),
                    Expanded(child: Text(line, style: context.text.body)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Sharing banner: visible only while the user is sharing. Shows the live
/// line from the existing sharing state with a `Parar` action that uses
/// the existing stop logic. Nothing renders when not sharing.
class _SharingBanner extends ConsumerWidget {
  /// Creates the banner.
  const _SharingBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TripController? controller = ref.watch(tripHostProvider);
    if (controller == null) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? child) {
        if (!tripInProgress(controller.state)) {
          return const SizedBox.shrink();
        }
        final String line =
            controller.lineId?.toString() ?? controller.lineLabel;
        final String message = UiStrings.sharingNow(line);
        return Semantics(
          label: message,
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SurfaceCard(
                child: Row(
                  children: <Widget>[
                    const LiveDot(certainty: Certainty.live, size: 8),
                    const SizedBox(width: Space.x2),
                    Expanded(
                      child: Text(message, style: context.text.bodyStrong),
                    ),
                    const SizedBox(width: Space.x2),
                    TextButton(
                      onPressed: () => unawaited(controller.endTrip()),
                      child: const Text(UiStrings.stop),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.x4),
            ],
          ),
        );
      },
    );
  }
}
