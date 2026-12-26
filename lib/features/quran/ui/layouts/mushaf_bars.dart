import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/app_navigator.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_pagination.dart';
import 'package:ibad_al_rahmann/core/services/intro_service.dart';
import 'package:ibad_al_rahmann/core/theme/app_assets.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/services/bookmark_service.dart';
import 'package:ibad_al_rahmann/features/quran/ui/optional_mushaf_hizb_data.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_hizb_data.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/bookmark_widget/bookmarks_dialog.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/fehres/quran_fehres_dialog.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/menus/mushaf_settings_panel.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/mushaf_widgets.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/search/mobile_quran_search_widget.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/ui/quran_readers_screen.dart';

/// Shared, parameterised Mushaf bars (phone + tablet, min layout).
///
/// Yousef tuned the phone and tablet bars separately and suffered for
/// it, so the geometry now lives in exactly one place per bar — but
/// every parameter VALUE below is the exact value the corresponding
/// bar used before unification (recorded 2026-12-18, pinned by
/// test/mushaf_bar_dimensions_test.dart). Unification changed code
/// sharing only, not geometry:
///
/// Bottom section (min layout), before == after:
///   phone : circle 50.h, bookmark icon 35.sp, action icon 30.sp,
///           juz' 19.sp, hizb chip gap 2.h, chip padding 10.w/2.h,
///           chip radius 8.r, chip text 11.sp, full-width wrapper,
///           Row mainAxisSize.min, primary-coloured circles.
///   tablet: circle 75, bookmark icon 60, action icon 50, juz' 30,
///           no hizb chip, no wrapper, Row mainAxisSize.max,
///           surface-coloured circles.
///   (The standalone flag / colour-lens circles are gone; the third
///   circle kept its size through settings and, since the Dec 25
///   batch, is the audio-Mushaf circle — settings moved up beside
///   the i in the top bar. Element sizes are unchanged.)
///
/// Top bar row (min layout), before == after:
///   phone : top padding 0, horizontal padding 2.w, menu svg 30.h,
///           auto-scroll icon 28.w, back icon 26.w, gap below row 5,
///           Column mainAxisAlignment.start, trailing icons ungrouped.
///   tablet: top padding 12, horizontal padding 16, menu svg 45,
///           no auto-scroll icon, back icon 32, gap below row 0,
///           Column mainAxisAlignment.spaceBetween, trailing icons
///           grouped in an inner Row.
///   Settings/info icons had no explicit size on either form factor
///   (svg intrinsic / IconButton default) and still have none.
///
/// The one deliberate non-geometry change: tablet icons were fixed
/// white (and its svgs untinted), unreadable on light paper. Icon
/// colours are now contrast-derived on both form factors
/// (QuranColors.onAccent / readableOn / scaffold-luminance content
/// colour, the phone bar's existing rule).
enum MushafBarUnit { raw, h, w, sp, r }

/// One bar dimension: the exact pre-unification value plus the unit it
/// was expressed in (raw logical pixels vs flutter_screenutil units).
class MushafBarDimension {
  final double value;
  final MushafBarUnit unit;

  const MushafBarDimension(this.value, this.unit);

  double resolve() => switch (unit) {
    MushafBarUnit.raw => value,
    MushafBarUnit.h => value.h,
    MushafBarUnit.w => value.w,
    MushafBarUnit.sp => value.sp,
    MushafBarUnit.r => value.r,
  };
}

/// Parameters for the min-layout bottom section.
class MinBottomBarParams {
  final MushafBarDimension circleSize;
  final MushafBarDimension bookmarkIconSize;
  final MushafBarDimension actionIconSize;
  final MushafBarDimension juzFontSize;

  /// Phone shows the hizb chip under the juz' name; tablet does not.
  final bool showHizbChip;
  final MushafBarDimension? chipGap;
  final MushafBarDimension? chipHorizontalPadding;
  final MushafBarDimension? chipVerticalPadding;
  final MushafBarDimension? chipRadius;
  final MushafBarDimension? chipFontSize;

  /// Phone wraps the row in a full-width SizedBox; tablet does not.
  final bool fullWidthWrapper;

  /// Phone Row is mainAxisSize.min; tablet Row is mainAxisSize.max.
  final bool rowMainAxisSizeMin;

  /// Phone circles are primary-coloured; tablet circles are
  /// surface-coloured.
  final bool circlesOnSurface;

  /// Phone juz' text uses the scaffold-luminance content colour;
  /// tablet juz' text uses the theme headline colour.
  final bool juzUsesContentColor;

  const MinBottomBarParams({
    required this.circleSize,
    required this.bookmarkIconSize,
    required this.actionIconSize,
    required this.juzFontSize,
    required this.showHizbChip,
    this.chipGap,
    this.chipHorizontalPadding,
    this.chipVerticalPadding,
    this.chipRadius,
    this.chipFontSize,
    required this.fullWidthWrapper,
    required this.rowMainAxisSizeMin,
    required this.circlesOnSurface,
    required this.juzUsesContentColor,
  });

  static const mobile = MinBottomBarParams(
    circleSize: MushafBarDimension(50, MushafBarUnit.h),
    bookmarkIconSize: MushafBarDimension(35, MushafBarUnit.sp),
    actionIconSize: MushafBarDimension(30, MushafBarUnit.sp),
    juzFontSize: MushafBarDimension(19, MushafBarUnit.sp),
    showHizbChip: true,
    chipGap: MushafBarDimension(2, MushafBarUnit.h),
    chipHorizontalPadding: MushafBarDimension(10, MushafBarUnit.w),
    chipVerticalPadding: MushafBarDimension(2, MushafBarUnit.h),
    chipRadius: MushafBarDimension(8, MushafBarUnit.r),
    chipFontSize: MushafBarDimension(11, MushafBarUnit.sp),
    fullWidthWrapper: true,
    rowMainAxisSizeMin: true,
    circlesOnSurface: false,
    juzUsesContentColor: true,
  );

  static const tablet = MinBottomBarParams(
    circleSize: MushafBarDimension(75, MushafBarUnit.raw),
    bookmarkIconSize: MushafBarDimension(60, MushafBarUnit.raw),
    actionIconSize: MushafBarDimension(50, MushafBarUnit.raw),
    juzFontSize: MushafBarDimension(30, MushafBarUnit.raw),
    showHizbChip: false,
    fullWidthWrapper: false,
    rowMainAxisSizeMin: false,
    circlesOnSurface: true,
    juzUsesContentColor: false,
  );
}

/// Parameters for the min-layout top bar.
class QuranTopBarParams {
  final MushafBarDimension topPadding;
  final MushafBarDimension horizontalPadding;
  final MushafBarDimension menuIconHeight;
  final MushafBarDimension backIconSize;

  /// Auto-scroll toggle icon size; null = no such button (phone mini).
  final MushafBarDimension? autoScrollIconSize;
  final MushafBarDimension gapBelowRow;

  /// Tablet groups settings/info/back in an inner Row; phone does not.
  final bool groupTrailing;

  /// Tablet Column is spaceBetween; phone Column is start.
  final bool columnSpaceBetween;

  const QuranTopBarParams({
    required this.topPadding,
    required this.horizontalPadding,
    required this.menuIconHeight,
    required this.backIconSize,
    this.autoScrollIconSize,
    required this.gapBelowRow,
    required this.groupTrailing,
    required this.columnSpaceBetween,
  });

  static const mobile = QuranTopBarParams(
    topPadding: MushafBarDimension(0, MushafBarUnit.raw),
    horizontalPadding: MushafBarDimension(2, MushafBarUnit.w),
    menuIconHeight: MushafBarDimension(30, MushafBarUnit.h),
    backIconSize: MushafBarDimension(26, MushafBarUnit.w),
    autoScrollIconSize: MushafBarDimension(28, MushafBarUnit.w),
    gapBelowRow: MushafBarDimension(5, MushafBarUnit.raw),
    groupTrailing: false,
    columnSpaceBetween: false,
  );

  static const tablet = QuranTopBarParams(
    topPadding: MushafBarDimension(12, MushafBarUnit.raw),
    horizontalPadding: MushafBarDimension(16, MushafBarUnit.raw),
    menuIconHeight: MushafBarDimension(45, MushafBarUnit.raw),
    backIconSize: MushafBarDimension(32, MushafBarUnit.raw),
    autoScrollIconSize: MushafBarDimension(34, MushafBarUnit.raw),
    gapBelowRow: MushafBarDimension(0, MushafBarUnit.raw),
    groupTrailing: true,
    columnSpaceBetween: true,
  );
}

/// Contrast-derived content colour for bar icons/text sitting directly
/// on the scaffold (paper) background — the phone bar's existing rule,
/// now shared with tablet (which previously hard-coded white).
Color mushafBarContentColor(BuildContext context) {
  final bg = Theme.of(context).scaffoldBackgroundColor;
  return bg.computeLuminance() > 0.5 ? Colors.black : Colors.white;
}

/// Min-layout bottom section, shared by phone and tablet.
///
/// Children: bookmarks circle · juz' name (+ hizb chip on phone) ·
/// audio-Mushaf circle (المصحف الصوتي) in the settings circle's old
/// place (Dec 25 batch): settings moved up beside the i (info)
/// button in [QuranTopBarShell], and the audio Mushaf left the
/// single-tap bar for this circle.
class MinQuranBottomSection extends StatelessWidget {
  final MinBottomBarParams params;

  const MinQuranBottomSection({super.key, required this.params});

  void _showBookmarksDialog(BuildContext context) {
    final bookmarks = BookmarkService.getAllBookmarks();
    final versePlayerCubit = context.read<VersePlayerCubit>();
    final quranCubit = context.read<QuranCubit>();

    if (bookmarks.isEmpty) {
      showDialog(
        context: context,
        builder: (context) {
          final paper = mushafPaperColorOf(context);
          final onPaper = QuranColors.onPaper(paper);
          return AlertDialog(
            // Paper surface, never onPrimary (white in dark mode —
            // Yousef 2026-12-19: bookmarks background was white).
            backgroundColor: QuranColors.paperSurface(paper),
            surfaceTintColor: Colors.transparent,
            title: Text(
              'الآيات المحفوظة',
              style: TextStyle(
                fontFamily: 'cairo',
                fontWeight: FontWeight.bold,
                color: onPaper,
              ),
            ),
            content: Text(
              'لم تقم بحفظ أى آية إلى الآن',
              style: TextStyle(fontFamily: 'cairo', color: onPaper),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'حسنًا',
                  style: TextStyle(fontFamily: 'cairo', color: onPaper),
                ),
              ),
            ],
          );
        },
      );
    } else {
      showDialog(
        context: context,
        builder: (context) => MultiBlocProvider(
          providers: [
            BlocProvider.value(value: versePlayerCubit),
            BlocProvider.value(value: quranCubit),
          ],
          child: const BookmarksDialog(),
        ),
      );
    }
  }

  Widget _circle({
    required BuildContext context,
    required IconData icon,
    required MushafBarDimension iconSize,
    required VoidCallback onTap,
    String? semanticsLabel,
  }) {
    final circleColor = params.circlesOnSurface
        ? context.surfaceColor
        : Theme.of(context).colorScheme.primary;
    // Contrast-derived icon colour (tablet was fixed white before).
    final iconColor = QuranColors.onAccent(circleColor);
    final size = params.circleSize.resolve();
    final circle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: circleColor),
      child: Icon(icon, color: iconColor, size: iconSize.resolve()),
    );
    return GestureDetector(
      onTap: onTap,
      child: semanticsLabel == null
          ? circle
          : Semantics(button: true, label: semanticsLabel, child: circle),
    );
  }

  @override
  Widget build(BuildContext context) {
    final contentColor = mushafBarContentColor(context);
    final gold = QuranColors.mushafGold(mushafPaperColorOf(context));
    final row = Row(
      mainAxisSize: params.rowMainAxisSizeMin
          ? MainAxisSize.min
          : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _circle(
          context: context,
          icon: Icons.bookmark,
          iconSize: params.bookmarkIconSize,
          onTap: () => _showBookmarksDialog(context),
        ),
        BlocBuilder<QuranCubit, QuranState>(
          buildWhen: (previous, current) {
            return previous.juzNumber != current.juzNumber ||
                (params.showHizbChip &&
                    previous.currentPage != current.currentPage);
          },
          builder: (context, state) {
            final juzText = Text(
              state.juzNumber.toJuzName,
              style: context.headlineLarge.copyWith(
                fontSize: params.juzFontSize.resolve(),
                color: params.juzUsesContentColor ? contentColor : null,
              ),
            );
            if (!params.showHizbChip) return juzText;
            final pageNum = state.currentPage ?? 1;
            final hizbLabel = MushafPagination.isBuiltin
                ? QuranHizbData.activeLabelForPage(pageNum)
                : OptionalMushafHizbData.activeLabelForPage(pageNum);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                juzText,
                SizedBox(height: params.chipGap!.resolve()),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: params.chipHorizontalPadding!.resolve(),
                    vertical: params.chipVerticalPadding!.resolve(),
                  ),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(
                      params.chipRadius!.resolve(),
                    ),
                    border: Border.all(color: gold.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    hizbLabel,
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: params.chipFontSize!.resolve(),
                      fontWeight: FontWeight.bold,
                      color: gold,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        _circle(
          context: context,
          icon: Icons.headphones_rounded,
          iconSize: params.actionIconSize,
          semanticsLabel: 'المصحف الصوتي',
          onTap: () => context.push(const QuranReadersScreen(paperColor: null)),
        ),
      ],
    );
    if (!params.fullWidthWrapper) return row;
    return SizedBox(width: double.infinity, child: row);
  }
}

/// Min-layout top bar shell, shared by phone and tablet: the icon row
/// (fehres · search · [auto-scroll] · settings gear beside the i ·
/// info · back) above the surah list. The surah-list subtree itself stays with each
/// form factor's wrapper because phone and tablet watch different
/// cubit types for its theme (QuranThemeCubit vs ThemeCubit) — only
/// the duplicated row/shell is unified, so no geometry or provider
/// behaviour changes there.
///
/// The settings gear sits beside the i (info) button (Dec 25 batch)
/// and opens [MushafSettingsPanel]; its old bottom-section circle is
/// now the audio-Mushaf (المصحف الصوتي) button.
class QuranTopBarShell extends StatelessWidget {
  final QuranTopBarParams params;
  final VoidCallback? onToggleAutoScroll;
  final bool isAutoScrolling;

  /// The Expanded surah-list subtree, supplied by the wrapper.
  final Widget surahList;

  const QuranTopBarShell({
    super.key,
    required this.params,
    required this.surahList,
    this.onToggleAutoScroll,
    this.isAutoScrolling = false,
  });

  void _showFehresDialog(BuildContext context) {
    final cubit = context.read<QuranCubit>();
    showDialog(
      context: context,
      builder: (context) {
        return BlocProvider.value(
          value: cubit,
          child: const QuranFehresDialog(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final contentColor = mushafBarContentColor(context);
    // Settings gear up beside the i (info) button (Dec 25 batch);
    // the bottom circle it vacated is now the audio Mushaf.
    final trailing = <Widget>[
      IconButton(
        onPressed: () => MushafSettingsPanel.show(context),
        tooltip: 'إعدادات المصحف',
        icon: Icon(Icons.settings_rounded, color: contentColor),
      ),
      IconButton(
        onPressed: () => IntroService.showQuranIntro(context),
        icon: Icon(Icons.info_outline, color: contentColor),
      ),
      IconButton(
        onPressed: () => context.pop(),
        icon: Icon(
          Icons.arrow_forward_ios_rounded,
          color: contentColor,
          size: params.backIconSize.resolve(),
        ),
      ),
    ];
    return Padding(
      padding: EdgeInsets.only(top: params.topPadding.resolve()),
      child: Column(
        mainAxisAlignment: params.columnSpaceBetween
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: params.horizontalPadding.resolve(),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => _showFehresDialog(context),
                  icon: SvgPicture.asset(
                    AppAssets.svgsMenu,
                    height: params.menuIconHeight.resolve(),
                    colorFilter: ColorFilter.mode(
                      contentColor,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
                const MobileQuranSearch(),
                if (params.autoScrollIconSize != null &&
                    onToggleAutoScroll != null)
                  IconButton(
                    onPressed: onToggleAutoScroll,
                    icon: Icon(
                      isAutoScrolling
                          ? Icons.stop_circle_outlined
                          : Icons.keyboard_double_arrow_down,
                      color: isAutoScrolling ? Colors.red : contentColor,
                      size: params.autoScrollIconSize!.resolve(),
                    ),
                  ),
                if (params.groupTrailing)
                  Row(children: trailing)
                else
                  ...trailing,
              ],
            ),
          ),
          if (params.gapBelowRow.value != 0)
            SizedBox(height: params.gapBelowRow.resolve()),
          Expanded(child: surahList),
        ],
      ),
    );
  }
}
