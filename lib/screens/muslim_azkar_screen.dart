import 'dart:async';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_components.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_image_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_images.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/azkar/after_prayer_azkar_config.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'azkar_page.dart';
import 'azkar_statistics_screen.dart';
import 'ruqyah_screen.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

/// Azkar hub: standard app bar, two tonal actions, and the approved
/// 2×2 grid of gold image tiles for the four categories. Navigation,
/// alerts prefs and scheduling behaviour are unchanged; the reader
/// behind each tile is not touched.
class MuslimAzkarScreen extends StatelessWidget {
  const MuslimAzkarScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final categories = <({String imagePath, String title, Widget target})>[
      (
        imagePath: AppImages.goldAzkarMorning,
        title: 'أذكار الصباح',
        target: const AzkarPage(
          title: 'أذكار الصباح',
          jsonFile: 'morning.json',
          image: 'assets/images/morning.jpg',
        ),
      ),
      (
        imagePath: AppImages.goldAzkarEvening,
        title: 'أذكار المساء',
        target: const AzkarPage(
          title: 'أذكار المساء',
          jsonFile: 'evening.json',
          image: 'assets/images/night.jpg',
        ),
      ),
      (
        imagePath: AppImages.goldAzkarAfterPrayer,
        title: 'الأذكار بعد الصلاة',
        target: const AzkarPage(
          title: 'الأذكار بعد الصلاة',
          jsonFile: 'prayer.json',
          image: 'assets/images/mosque.jpg',
        ),
      ),
      (
        imagePath: AppImages.goldAzkarRuqyah,
        title: 'الرقية الشرعية',
        target: const RuqyahScreen(),
      ),
    ];

    return Scaffold(
      backgroundColor: AppSurface.page(Theme.of(context)),
      appBar: const AppTopBar(title: 'الأذكار'),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppSpacing.page,
                AppSpacing.page,
                AppSpacing.page,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _HubActionButton(
                      icon: Icons.bar_chart,
                      label: 'الإحصائيات',
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AzkarStatisticsScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: _HubActionButton(
                      icon: Icons.notifications,
                      label: 'التنبيهات',
                      onPressed: () => _showNotificationSettings(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.section),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AppSpacing.page,
                  0,
                  AppSpacing.page,
                  AppSpacing.page,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: AppSpacing.md,
                  mainAxisSpacing: AppSpacing.md,
                  childAspectRatio: appImageGridAspectRatio(context),
                ),
                itemCount: categories.length,
                itemBuilder: (context, index) {
                  final category = categories[index];
                  return AppImageCard(
                    key: ValueKey('azkar-${category.title}'),
                    imagePath: category.imagePath,
                    title: category.title,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => category.target),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showNotificationSettings(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppSurface.sheet(scheme),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.sheetTopRadius,
        side: scheme.brightness == Brightness.dark
            ? AppSurface.border(scheme)
            : BorderSide.none,
      ),
      builder: (context) => const _AzkarAlertsSheet(),
    );
  }
}

class _HubActionButton extends StatelessWidget {
  const _HubActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MetallicOutlinedButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, AppSizes.touchTarget),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
        textStyle: AppText.labelLarge(scheme.onPrimaryContainer),
        backgroundColor: scheme.brightness == Brightness.dark
            ? AppSurface.tonal(scheme)
            : null,
        foregroundColor: scheme.brightness == Brightness.dark
            ? scheme.onPrimaryContainer
            : null,
        side: scheme.brightness == Brightness.dark
            ? AppSurface.border(scheme)
            : null,
      ),
      icon: Icon(icon, size: AppSizes.iconSmall),
      label: Text(label),
    );
  }
}

class _AzkarAlertsSheet extends StatefulWidget {
  const _AzkarAlertsSheet();

  @override
  State<_AzkarAlertsSheet> createState() => _AzkarAlertsSheetState();
}

class _AzkarAlertsSheetState extends State<_AzkarAlertsSheet> {
  // State
  String _morningMode = 'sound'; // 'sound' | 'silent_notif' | 'none'
  String _eveningMode = 'sound';
  String _afterPrayerMode = AfterPrayerAzkarConfig.defaultMode;
  int _afterPrayerDelayMinutes = AfterPrayerAzkarConfig.defaultDelayMinutes;
  bool _ruqyahEnabled = false;
  bool _saving = false;

  TimeOfDay _morningTime = const TimeOfDay(hour: 6, minute: 0);
  TimeOfDay _eveningTime = const TimeOfDay(hour: 17, minute: 0);

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = CacheHelper.prefs;
    final ruqyahEnabled = prefs.getBool('azkar_ruqyah_enabled') ?? false;
    if (!mounted) return;
    setState(() {
      _ruqyahEnabled = ruqyahEnabled;
      final morningLegacy = prefs.getBool('notif_azkar_morning') ?? true;
      _morningMode =
          prefs.getString('azkar_morning_mode') ??
          (morningLegacy ? 'sound' : 'none');

      final eveningLegacy = prefs.getBool('notif_azkar_evening') ?? true;
      _eveningMode =
          prefs.getString('azkar_evening_mode') ??
          (eveningLegacy ? 'sound' : 'none');

      final m = (prefs.getString('time_azkar_morning') ?? "06:00").split(":");
      _morningTime = TimeOfDay(hour: int.parse(m[0]), minute: int.parse(m[1]));

      final e = (prefs.getString('time_azkar_evening') ?? "17:00").split(":");
      _eveningTime = TimeOfDay(hour: int.parse(e[0]), minute: int.parse(e[1]));

      _afterPrayerMode = AfterPrayerAzkarConfig.resolveMode(
        storedMode: prefs.getString(AfterPrayerAzkarConfig.modeKey),
        legacyEnabled: prefs.getBool(AfterPrayerAzkarConfig.enabledKey),
      );
      _afterPrayerDelayMinutes = AfterPrayerAzkarConfig.clampDelayMinutes(
        prefs.getInt(AfterPrayerAzkarConfig.delayMinutesKey),
      );
    });
  }

  Future<void> _savePrefs() async {
    final prefs = CacheHelper.prefs;
    await prefs.setString('azkar_morning_mode', _morningMode);
    await prefs.setBool('notif_azkar_morning', _morningMode != 'none');

    await prefs.setString('azkar_evening_mode', _eveningMode);
    await prefs.setBool('notif_azkar_evening', _eveningMode != 'none');

    await prefs.setString(
      'time_azkar_morning',
      "${_morningTime.hour}:${_morningTime.minute}",
    );
    await prefs.setString(
      'time_azkar_evening',
      "${_eveningTime.hour}:${_eveningTime.minute}",
    );
    await prefs.setString(AfterPrayerAzkarConfig.modeKey, _afterPrayerMode);
    await prefs.setBool(
      AfterPrayerAzkarConfig.enabledKey,
      _afterPrayerMode != 'none',
    );
    await prefs.setInt(
      AfterPrayerAzkarConfig.delayMinutesKey,
      AfterPrayerAzkarConfig.clampDelayMinutes(_afterPrayerDelayMinutes),
    );
    await prefs.setBool('azkar_ruqyah_enabled', _ruqyahEnabled);
  }

  /// Persist, close the sheet and confirm — in that order. The full
  /// notification rebuild runs in the background (AI_RULES 4/10: never
  /// block the UI or the pop on scheduling); awaiting it here left the
  /// sheet open with no feedback whenever the rebuild was slow or threw
  /// (Yousef, 2026-12-15: «مش بيطلع اي رد انه اتحفظ ومش بيقفل النافذة»).
  Future<void> _onSavePressed() async {
    if (_saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await _savePrefs();
    } catch (error) {
      AppLogger.logEvent('AzkarAlerts', 'save_failed', {
        'safe_failure_type': error.runtimeType.toString(),
      });
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذّر الحفظ، حاول مرة أخرى')),
      );
      return;
    }
    navigator.pop();
    messenger.showSnackBar(const SnackBar(content: Text('تم الحفظ')));
    unawaited(
      PrayerService().scheduleNotifications().catchError((Object error) {
        AppLogger.logEvent('AzkarAlerts', 'reschedule_failed', {
          'safe_failure_type': error.runtimeType.toString(),
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.fromSTEB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.page + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'تنبيهات الأذكار',
              style: AppText.titleLarge(scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.section),
            _AzkarModeSection(
              title: 'أذكار الصباح',
              mode: _morningMode,
              onModeChanged: (v) => setState(() => _morningMode = v),
              time: _morningTime,
              onTime: (t) => setState(() => _morningTime = t),
            ),
            Divider(height: AppSpacing.xl, color: scheme.outlineVariant),
            _AzkarModeSection(
              title: 'أذكار المساء',
              mode: _eveningMode,
              onModeChanged: (v) => setState(() => _eveningMode = v),
              time: _eveningTime,
              onTime: (t) => setState(() => _eveningTime = t),
            ),
            Divider(height: AppSpacing.xl, color: scheme.outlineVariant),
            _AzkarModeSection(
              title: 'أذكار بعد الصلاة',
              mode: _afterPrayerMode,
              onModeChanged: (v) => setState(() => _afterPrayerMode = v),
              delayMinutes: _afterPrayerDelayMinutes,
              onDelayChanged: (v) =>
                  setState(() => _afterPrayerDelayMinutes = v),
            ),
            Divider(height: AppSpacing.xl, color: scheme.outlineVariant),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'تذكير الرقية صباحًا ومساءً',
                style: AppText.titleMedium(scheme.onSurface),
              ),
              subtitle: Text(
                'إشعار صامت في أوقات الأذكار المحددة، مستقل عن تفعيل أذكار الصباح والمساء',
                style: AppText.bodyMedium(scheme.onSurfaceVariant),
              ),
              value: _ruqyahEnabled,
              inactiveTrackColor: scheme.brightness == Brightness.dark
                  ? Colors.black
                  : null,
              inactiveThumbColor: scheme.brightness == Brightness.dark
                  ? scheme.onSurfaceVariant
                  : null,
              trackOutlineColor: scheme.brightness == Brightness.dark
                  ? WidgetStatePropertyAll(scheme.outlineVariant)
                  : null,
              onChanged: (value) => setState(() => _ruqyahEnabled = value),
            ),
            const SizedBox(height: AppSpacing.section),
            MetallicButton(
              onPressed: _saving ? null : _onSavePressed,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, AppSizes.touchTarget),
                shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
                textStyle: AppText.labelLarge(scheme.onPrimary),
              ),
              child: Text(_saving ? 'جاري الحفظ...' : 'حفظ الإعدادات'),
            ),
          ],
        ),
      ),
    );
  }
}

/// One category's alert mode: title + time, then a SegmentedButton for
/// صوت / إشعار صامت / بدون (proposal §9.1). Same three stored values
/// ('sound' | 'silent_notif' | 'none') as before — UI only.
class _AzkarModeSection extends StatelessWidget {
  const _AzkarModeSection({
    required this.title,
    required this.mode,
    required this.onModeChanged,
    this.time,
    this.onTime,
    this.delayMinutes,
    this.onDelayChanged,
  });

  final String title;
  final String mode;
  final ValueChanged<String> onModeChanged;

  /// Fixed clock time (morning/evening) — or, for أذكار بعد الصلاة, the
  /// delay in minutes after each prayer ([delayMinutes]).
  final TimeOfDay? time;
  final ValueChanged<TimeOfDay>? onTime;
  final int? delayMinutes;
  final ValueChanged<int>? onDelayChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: AppText.titleMedium(scheme.onSurface)),
            ),
            if (mode != 'none' && delayMinutes != null)
              TextButton.icon(
                onPressed: () async {
                  final picked = await showDialog<int>(
                    context: context,
                    builder: (context) => SimpleDialog(
                      title: const Text('بعد الصلاة بـ'),
                      children: [
                        for (final option
                            in AfterPrayerAzkarConfig.delayOptions)
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(context, option),
                            child: Row(
                              children: [
                                Icon(
                                  option == delayMinutes
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  size: AppSizes.iconSmall,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Text(
                                  option == 0
                                      ? 'فورًا مع وقت الصلاة'
                                      : 'بعد $option دقيقة',
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                  if (picked != null) onDelayChanged?.call(picked);
                },
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, AppSizes.touchTarget),
                  foregroundColor: scheme.primary,
                  textStyle: AppText.labelLarge(scheme.primary),
                ),
                icon: const Icon(Icons.schedule, size: AppSizes.iconSmall),
                label: Text(
                  delayMinutes == 0 ? 'فورًا' : 'بعد $delayMinutes دقيقة',
                ),
              )
            else if (mode != 'none' && time != null)
              TextButton.icon(
                onPressed: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: time!,
                  );
                  if (t != null) onTime?.call(t);
                },
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, AppSizes.touchTarget),
                  foregroundColor: scheme.primary,
                  textStyle: AppText.labelLarge(scheme.primary),
                ),
                icon: const Icon(Icons.schedule, size: AppSizes.iconSmall),
                label: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${time!.hour.toString().padLeft(2, '0')}:'
                    '${time!.minute.toString().padLeft(2, '0')}',
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'sound',
              icon: Icon(Icons.volume_up, size: AppSizes.iconSmall),
              label: Text('صوت'),
            ),
            ButtonSegment(
              value: 'silent_notif',
              icon: Icon(
                Icons.notifications_outlined,
                size: AppSizes.iconSmall,
              ),
              label: Text('صامت'),
            ),
            ButtonSegment(
              value: 'none',
              icon: Icon(Icons.block_outlined, size: AppSizes.iconSmall),
              label: Text('بدون'),
            ),
          ],
          selected: {mode},
          onSelectionChanged: (selection) => onModeChanged(selection.first),
          style:
              SegmentedButton.styleFrom(
                minimumSize: const Size(0, AppSizes.touchTarget),
                textStyle: AppText.labelMedium(scheme.onSurface),
              ).copyWith(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (scheme.brightness != Brightness.dark) return null;
                  return states.contains(WidgetState.selected)
                      ? AppSurface.tonal(scheme)
                      : Colors.black;
                }),
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (scheme.brightness != Brightness.dark) return null;
                  return states.contains(WidgetState.selected)
                      ? scheme.onPrimaryContainer
                      : scheme.onSurface;
                }),
                side: WidgetStatePropertyAll(
                  BorderSide(color: scheme.outlineVariant),
                ),
              ),
        ),
        if (mode != 'none') ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            mode == 'sound' ? 'تنبيه مع صوت' : 'تنبيه صامت (إشعار فقط)',
            style: AppText.bodySmall(scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
