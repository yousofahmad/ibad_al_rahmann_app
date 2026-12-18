import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/theme/quran_theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';

/// Mushaf colour selection (قائمة الألوان): colour family circles,
/// the فاتح/غامق mode toggle, and the custom-colour picker.
///
/// Mode and paper are independent: switching to dark here never
/// forces a dark paper — it only shows an inline hint when the
/// current paper is bright. Contrast warnings (preset and custom)
/// are warn-only and never block a choice.
class QuranThemeSelectionDialog extends StatelessWidget {
  const QuranThemeSelectionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final themeCubit = context.read<QuranThemeCubit>();
    // The actual current paper, so warnings/previews judge the real
    // pairing instead of assuming white.
    final paper = themeCubit.currentPaperColor;

    final themes = <({String name, String key, Color color})>[
      (name: 'اللون الأزرق', key: 'blue', color: QuranColors.accentBlue),
      (name: 'اللون الأحمر', key: 'red', color: QuranColors.accentRed),
      (name: 'اللون السماوي', key: 'cyan', color: QuranColors.accentCyan),
      (name: 'اللون الأخضر', key: 'green', color: QuranColors.accentGreen),
      (name: 'لون مخصص', key: 'custom', color: Colors.black),
    ];

    void showColorPicker(BuildContext ctx, String currentThemeKey) {
      Color pickerColor = QuranColors.accentBlue;
      if (currentThemeKey.startsWith('custom_')) {
        final hex = currentThemeKey.replaceFirst('custom_', '');
        try {
          pickerColor = Color(int.parse(hex, radix: 16));
        } catch (_) {}
      }

      showDialog(
        context: ctx,
        builder: (context) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              // Warn against the ACTUAL current paper, not white.
              final warn = QuranColors.needsContrastWarning(
                accent: pickerColor,
                paper: paper,
              );
              final surface = QuranColors.paperSurface(paper);
              final onSurface = QuranColors.onPaper(paper);
              final accentText = QuranColors.adjustedForText(
                pickerColor,
                surface,
              );
              return AlertDialog(
                backgroundColor: surface,
                surfaceTintColor: Colors.transparent,
                title: Text(
                  'اختر لون المصحف',
                  style: TextStyle(fontFamily: 'cairo', color: onSurface),
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ColorPicker(
                        pickerColor: pickerColor,
                        onColorChanged: (color) {
                          setDialogState(() => pickerColor = color);
                        },
                        pickerAreaHeightPercent: 0.8,
                      ),
                      // Accent header sample: exact colour as a header
                      // band, with its contrast-derived text colour.
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: pickerColor,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(12),
                          ),
                        ),
                        child: Text(
                          'سورة الفاتحة',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: QuranColors.onAccent(pickerColor),
                          ),
                        ),
                      ),
                      // Basmala preview on the real paper, accent text
                      // adjusted the same way headings are adjusted.
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: paper,
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(12),
                          ),
                          border: Border.all(
                            color: onSurface.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          'بِسْمِ اللَّهِ الرَّحْمَـٰنِ الرَّحِيمِ',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'uthmanic',
                            fontSize: 16,
                            color: QuranColors.accentForPaper(
                              pickerColor,
                              paper,
                            ),
                          ),
                        ),
                      ),
                      if (warn) ...[
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: QuranColors.adjustedForText(
                                Colors.deepOrange,
                                surface,
                              ),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'تنبيه: هذا اللون قد يجعل بعض النصوص صعبة القراءة على لون الورق الحالي. سيتم ضبط ألوان الخطوط تلقائيًا قدر الإمكان، ويمكنك حفظه رغم ذلك.',
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 13,
                                  color: onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    child: Text(
                      'إلغاء',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        color: accentText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                    },
                  ),
                  TextButton(
                    child: Text(
                      'حفظ',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        color: accentText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () {
                      final hex = pickerColor
                          .toARGB32()
                          .toRadixString(16)
                          .padLeft(8, '0');
                      themeCubit.selectTheme('custom_$hex');
                      Navigator.of(context).pop(); // close color picker
                      Navigator.of(ctx).pop(); // close theme dialog
                    },
                  ),
                ],
              );
            },
          );
        },
      );
    }

    return BlocBuilder<QuranThemeCubit, ThemeState>(
      builder: (context, state) {
        final isDark = state.mode == ThemeMode.dark;
        final currentTheme = isDark ? state.theme.dark : state.theme.light;
        final primary = currentTheme.primaryColor;
        final onPrimary = QuranColors.onAccent(primary);
        // Hint only — never force a paper change with the mode.
        final showDarkPaperHint = isDark && QuranColors.isLightPaper(paper);

        return Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            padding: EdgeInsets.all(20.w),
            decoration: BoxDecoration(
              color: primary,
              borderRadius: BorderRadius.circular(20.r),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 15,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'ألوان المصحف الأساسية',
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'cairo',
                    color: onPrimary,
                  ),
                ),
                SizedBox(height: 16.h),
                // فاتح/غامق — reflects the current Mushaf mode and
                // stays open so the user sees the change in place.
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode_rounded, size: 18),
                      label: Text('فاتح'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode_rounded, size: 18),
                      label: Text('غامق'),
                    ),
                  ],
                  selected: {isDark ? ThemeMode.dark : ThemeMode.light},
                  onSelectionChanged: (selection) {
                    themeCubit.setMode(selection.first);
                  },
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    backgroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? onPrimary
                          : Colors.transparent,
                    ),
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? primary
                          : onPrimary,
                    ),
                    side: WidgetStatePropertyAll(
                      BorderSide(color: onPrimary.withValues(alpha: 0.7)),
                    ),
                    textStyle: const WidgetStatePropertyAll(
                      TextStyle(
                        fontFamily: 'cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                if (showDarkPaperHint) ...[
                  SizedBox(height: 10.h),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: onPrimary,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'الوضع الغامق مفعّل ولون الورق الحالي فاتح. يمكنك تغيير لون الورق لدرجة داكنة من قائمة لون خلفية المصحف إن أردت.',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 12.sp,
                            color: onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                SizedBox(height: 20.h),
                FutureBuilder<String?>(
                  future: themeCubit.getCurrentThemeKey(),
                  builder: (context, snapshot) {
                    final currentThemeKey = snapshot.data ?? 'blue';
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 10.w,
                        mainAxisSpacing: 15.h,
                        childAspectRatio: 0.85,
                      ),
                      itemCount: themes.length,
                      itemBuilder: (context, index) {
                        final item = themes[index];
                        final isCustomSelection = item.key == 'custom';

                        var isSelected = false;
                        var colorToDisplay = item.color;
                        if (isCustomSelection) {
                          isSelected = currentThemeKey.startsWith('custom_');
                          if (isSelected) {
                            try {
                              colorToDisplay = Color(
                                int.parse(
                                  currentThemeKey.replaceFirst('custom_', ''),
                                  radix: 16,
                                ),
                              );
                            } catch (_) {}
                          }
                        } else {
                          isSelected = currentThemeKey == item.key;
                        }

                        // Warn-only: a preset that pairs poorly with
                        // the actual paper gets a small warning mark;
                        // it stays fully selectable.
                        final warn =
                            !isCustomSelection &&
                            QuranColors.needsContrastWarning(
                              accent: item.color,
                              paper: paper,
                            );

                        return GestureDetector(
                          onTap: () {
                            if (isCustomSelection) {
                              showColorPicker(context, currentThemeKey);
                            } else {
                              themeCubit.selectTheme(item.key);
                              Navigator.pop(context);
                            }
                          },
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 50.w,
                                height: 50.w,
                                decoration: BoxDecoration(
                                  color: colorToDisplay,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isSelected
                                        ? onPrimary
                                        : onPrimary.withValues(alpha: 0.35),
                                    width: isSelected ? 3 : 1,
                                  ),
                                  boxShadow: isSelected
                                      ? [
                                          BoxShadow(
                                            color: onPrimary.withValues(
                                              alpha: 0.3,
                                            ),
                                            blurRadius: 8,
                                            spreadRadius: 2,
                                          ),
                                        ]
                                      : [],
                                ),
                                child: isSelected
                                    ? Icon(
                                        Icons.check,
                                        color: QuranColors.readableOn(
                                          colorToDisplay,
                                        ),
                                      )
                                    : isCustomSelection
                                    ? const Icon(
                                        Icons.colorize,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                              SizedBox(height: 8.h),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      item.name,
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        fontFamily: 'cairo',
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                        color: onPrimary,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                  if (warn) ...[
                                    const SizedBox(width: 4),
                                    Tooltip(
                                      message:
                                          'قد يصعب قراءته على لون الورق الحالي',
                                      child: Icon(
                                        Icons.warning_amber_rounded,
                                        size: 14.sp,
                                        color: const Color(0xFFFFC107),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
