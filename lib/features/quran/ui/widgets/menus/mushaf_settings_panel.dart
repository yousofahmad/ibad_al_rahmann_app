import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/theme/quran_theme_cubit.dart';
import 'package:ibad_al_rahmann/screens/mushaf_modes_screen.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';

import '../themes/quran_theme_selection_dialog.dart';
import 'mushaf_format_picker.dart';
import 'single_tap_menu.dart';
import '../../quran_colors.dart';
import '../mushaf_widgets.dart';

/// Unified Mushaf settings panel — THE settings entry inside the Mushaf
/// (Yousef 2026-12-18: «في الإعدادات بلاش زراير كتير»).
///
/// Every Mushaf surface reaches settings through its existing gear /
/// settings affordance (min-layout top bars, min-layout bottom section,
/// and the single-tap [PageActionBar] in full/wird/Kahf layouts), and
/// this panel is what opens. There are no standalone buttons for its
/// rows anymore — in particular the Personal Mushaf (المصحف الشخصي)
/// entry lives ONLY here, as a row showing its current state; the old
/// min-layout flag button and the PageActionBar «المصحف الشخصي» button
/// are removed.
///
/// Rows: الألوان (accent colours), لون الورق (paper colour palette),
/// فاتح/غامق (light/dark), التنسيقات (formats), المصحف الشخصي
/// (personal mushaf modes/students/sharing).
class MushafSettingsPanel extends StatefulWidget {
  /// Legacy/test hook: when provided, row taps report a selection key
  /// ('colors' / 'format' / 'paper' / 'personal') instead of navigating.
  /// Production entry is [show], which wires the real actions.
  final ValueChanged<String>? onSelectionChanged;

  /// Cubits captured by [show] from the caller's context, so row actions
  /// keep working after the sheet (and possibly the calling bar, e.g.
  /// the single-tap PageActionBar) is dismissed.
  final QuranCubit? quranCubit;
  final QuranThemeCubit? themeCubit;
  final NavigatorState? navigator;
  final ThemeData? callerTheme;
  final Color? paperColor;

  const MushafSettingsPanel({
    super.key,
    this.onSelectionChanged,
    this.quranCubit,
    this.themeCubit,
    this.navigator,
    this.callerTheme,
    this.paperColor,
  });

  /// Opens the panel as a modal bottom sheet. Captures the cubits,
  /// navigator and theme from [context] synchronously, before any
  /// caller-side dismissal can deactivate that context.
  static Future<void> show(BuildContext context) {
    QuranCubit? quranCubit;
    try {
      quranCubit = context.read<QuranCubit>();
    } catch (_) {
      quranCubit = null;
    }
    QuranThemeCubit? themeCubit;
    try {
      themeCubit = context.read<QuranThemeCubit>();
    } catch (_) {
      try {
        themeCubit = context.read<ThemeCubit>() as QuranThemeCubit;
      } catch (_) {
        themeCubit = null;
      }
    }
    final navigator = Navigator.of(context);
    final callerTheme = Theme.of(context);
    final paperColor = mushafPaperColorOf(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Root navigator + explicit barrier: opening from the
      // single-tap bar (which dismisses itself immediately) could
      // leave only the faded barrier on screen with the sheet
      // route stranded under the reader.
      useRootNavigator: true,
      isDismissible: true,
      enableDrag: true,
      barrierColor: Colors.black38,
      backgroundColor: Colors.transparent,
      builder: (_) => MushafSettingsPanel(
        quranCubit: quranCubit,
        themeCubit: themeCubit,
        navigator: navigator,
        callerTheme: callerTheme,
        paperColor: paperColor,
      ),
    );
  }

  @override
  State<MushafSettingsPanel> createState() => _MushafSettingsPanelState();
}

class _MushafSettingsPanelState extends State<MushafSettingsPanel> {
  bool get _isDark =>
      widget.themeCubit?.state.mode == ThemeMode.dark ||
      (widget.themeCubit == null &&
          Theme.of(context).brightness == Brightness.dark);

  void _openColors() {
    if (widget.onSelectionChanged != null) {
      widget.onSelectionChanged!('colors');
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    final themeCubit = widget.themeCubit;
    navigator.pop();
    if (themeCubit == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      showDialog(
        context: navigator.context,
        builder: (_) => BlocProvider<QuranThemeCubit>.value(
          value: themeCubit,
          child: const QuranThemeSelectionDialog(),
        ),
      );
    });
  }

  void _openPaperColor() {
    if (widget.onSelectionChanged != null) {
      widget.onSelectionChanged!('paper');
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    final quranCubit = widget.quranCubit;
    final themeCubit = widget.themeCubit;
    navigator.pop();
    if (quranCubit == null || themeCubit == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      PageActionBar.showColorPaletteFor(
        context: navigator.context,
        quranCubit: quranCubit,
        themeCubit: themeCubit,
        theme: widget.callerTheme,
      );
    });
  }

  /// فاتح/غامق: flips BOTH the persisted Mushaf mode and the paper
  /// colour (paper overrides mode visually), mirroring the ليل/نهار
  /// chips inside the paper-colour palette.
  void _setDark(bool dark) {
    final themeCubit = widget.themeCubit;
    if (themeCubit == null) return;
    if ((themeCubit.state.mode == ThemeMode.dark) != dark) {
      themeCubit.switchTheme();
    }
    final quranCubit = widget.quranCubit;
    if (quranCubit != null) {
      // Keep this surface's own paper when it already matches the
      // side (light paper = light, dark paper = dark); each surface
      // (main/wird/Kahf) keeps its independent colour.
      final current = quranCubit.state.isKahfMode
          ? quranCubit.state.kahfPaperColor
          : quranCubit.state.isWirdMode
          ? quranCubit.state.wirdPaperColor
          : quranCubit.state.quranPaperColor;
      if (current != null && QuranColors.isLightPaper(current) != dark) {
        setState(() {});
        return;
      }
      final color = dark ? QuranColors.paperBlack : QuranColors.defaultPaper;
      if (quranCubit.state.isKahfMode) {
        quranCubit.setKahfColor(color);
      } else if (quranCubit.state.isWirdMode) {
        quranCubit.setWirdColor(color);
      } else {
        quranCubit.setPaperColor(color);
      }
    }
    setState(() {});
  }

  void _openFormats() {
    if (widget.onSelectionChanged != null) {
      widget.onSelectionChanged!('format');
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      MushafFormatPicker.show(
        navigator.context,
        mushafTheme: widget.callerTheme,
        paperColor: widget.paperColor,
      );
    });
  }

  void _openPersonalMushaf() {
    if (widget.onSelectionChanged != null) {
      widget.onSelectionChanged!('personal');
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      navigator.push(
        MaterialPageRoute(builder: (_) => const MushafModesScreen()),
      );
    });
  }

  /// Current Personal Mushaf state for the row subtitle, e.g.
  /// «معلم: أحمد (3 طلاب) + عام», «طالب», or «غير مفعّل».
  String get _personalStateLabel {
    final parts = <String>[];
    if (MushafMistakeService.isTeacherMode) {
      final students = MushafMistakeService.getStudents();
      final active = MushafMistakeService.activeStudent;
      if (active != null) {
        parts.add('معلم: ${active.name} (${students.length} طلاب)');
      } else {
        parts.add('معلم — لا يوجد طلاب بعد');
      }
    }
    if (MushafMistakeService.isStudentMode) parts.add('طالب');
    if (MushafMistakeService.isGeneralMode) parts.add('عام');
    if (parts.isEmpty) return 'غير مفعّل — اضغط لتفعيل تعليم الأخطاء';
    return parts.join(' + ');
  }

  @override
  Widget build(BuildContext context) {
    // Light/dark applies immediately, without closing the sheet:
    // rebuild on every theme/paper change and derive the panel's
    // own theme + paper from the live cubit state, not the values
    // captured when the sheet opened.
    Widget panel(BuildContext context) {
      final themeCubit = widget.themeCubit;
      final liveTheme = themeCubit == null
          ? widget.callerTheme
          : (themeCubit.state.mode == ThemeMode.dark
                ? themeCubit.state.theme.dark
                : themeCubit.state.theme.light);
      final quranCubit = widget.quranCubit;
      final livePaper = quranCubit == null
          ? widget.paperColor
          : (quranCubit.state.isKahfMode
                    ? quranCubit.state.kahfPaperColor
                    : quranCubit.state.isWirdMode
                    ? quranCubit.state.wirdPaperColor
                    : quranCubit.state.quranPaperColor) ??
                widget.paperColor;
      Widget content = _buildPanel(context, livePaper);
      if (liveTheme != null) {
        content = Theme(data: liveTheme, child: content);
      }
      return Container(
        decoration: BoxDecoration(
          color: QuranColors.paperSurface(livePaper),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: content,
      );
    }

    // Build a FRESH panel in every BlocBuilder callback. Returning
    // one captured `listened` widget made Flutter short-circuit the
    // update (identical widget), so light/dark and paper changes
    // never repainted the open sheet.
    Widget listened = Builder(builder: panel);
    if (widget.quranCubit != null) {
      listened = BlocBuilder<QuranCubit, QuranState>(
        bloc: widget.quranCubit,
        builder: (context, _) => Builder(builder: panel),
      );
    }
    if (widget.themeCubit != null) {
      final inner = listened;
      listened = BlocBuilder<QuranThemeCubit, ThemeState>(
        bloc: widget.themeCubit,
        builder: (context, _) => inner,
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: listened,
    );
  }

  Widget _buildPanel(BuildContext context, Color? livePaper) {
    final theme = Theme.of(context);
    final accent = theme.primaryColor;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.dividerColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('إعدادات المصحف', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            _SettingTile(
              icon: Icons.color_lens_outlined,
              title: 'الألوان',
              subtitle: 'لون المصحف الأساسي والهوامش',
              accent: accent,
              paperColor: livePaper,
              onTap: _openColors,
            ),
            const SizedBox(height: 8),
            _SettingTile(
              icon: Icons.format_color_fill_rounded,
              title: 'لون الورق',
              subtitle: 'لون خلفية الصفحة وهامشها',
              accent: accent,
              paperColor: livePaper,
              onTap: _openPaperColor,
            ),
            const SizedBox(height: 8),
            MushafCard(
              paperColor: livePaper,
              child: MetallicSwitchListTile(
                secondary: Icon(
                  _isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                  color: accent,
                ),
                title: const Text('فاتح / غامق'),
                subtitle: Text(
                  _isDark ? 'الوضع الحالي: غامق' : 'الوضع الحالي: فاتح',
                ),
                value: _isDark,
                onChanged: widget.themeCubit == null ? null : _setDark,
              ),
            ),
            const SizedBox(height: 8),
            _SettingTile(
              icon: Icons.auto_stories_outlined,
              title: 'تنسيقات المصحف',
              subtitle: 'تنزيل تنسيق مدعوم أو تفعيله',
              accent: accent,
              paperColor: livePaper,
              onTap: _openFormats,
            ),
            const SizedBox(height: 8),
            _SettingTile(
              icon: Icons.flag_rounded,
              title: 'المصحف الشخصي',
              subtitle: _personalStateLabel,
              accent: accent,
              paperColor: livePaper,
              onTap: _openPersonalMushaf,
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final Color? paperColor;
  final VoidCallback onTap;

  const _SettingTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    this.paperColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return MushafCard(
      paperColor: paperColor,
      child: ListTile(
        leading: Icon(icon, color: accent),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: Icon(Icons.chevron_right, color: accent),
        onTap: onTap,
      ),
    );
  }
}
