import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/app_navigator.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/models/searching_surah_model.dart';
import 'package:quran/quran.dart';

import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/mushaf_widgets.dart';

class FehresItemsListView extends StatelessWidget {
  const FehresItemsListView({
    super.key,
    required this.surahs,
    this.onSurface,
    this.paperColor,
  });
  final List<SearchingSurahModel> surahs;
  final Color? onSurface;

  /// Current Mushaf paper. Without it [MushafCard] fell back to the
  /// cream default, so on a dark paper the surah cards stayed white
  /// while their text was white too — unreadable (Yousef 2026-12-21).
  final Color? paperColor;

  @override
  Widget build(BuildContext context) {
    if (surahs.isEmpty) {
      return ListView.builder(
        itemCount: 8,
        itemBuilder: (_, __) => AppSkeleton.indexItem(),
      );
    }
    final cubit = context.read<QuranCubit>();
    // Text follows the paper the card is actually painted from, not
    // the app theme — the two disagree whenever the Mushaf paper
    // side differs from the app brightness.
    final defaultOnSurface = onSurface ?? QuranColors.onPaper(paperColor);
    final cardBg = QuranColors.paperCard(paperColor);

    return ListView.separated(
      itemCount: surahs.length,
      separatorBuilder: (context, index) =>
          Divider(color: defaultOnSurface.withValues(alpha: 0.12), height: 1),
      itemBuilder: (context, index) {
        final bool isActive =
            surahs.length == 114 && cubit.currentSurahIndex == index;
        final Color primary = Theme.of(context).primaryColor;
        final Color bgColor = isActive ? primary : Colors.transparent;

        final Color activeTextColor = QuranColors.onAccent(primary);

        final Color textColor = isActive ? activeTextColor : defaultOnSurface;
        // Secondary text measured against the real card fill: full
        // opacity on the active accent (alpha dropped cyan to
        // 3.2:1), and a composited-then-adjusted tone otherwise so
        // it always clears 4.5:1 on the paper card.
        final Color subTextColor = isActive
            ? activeTextColor
            : QuranColors.adjustedForText(
                Color.alphaBlend(
                  defaultOnSurface.withValues(alpha: 0.78),
                  cardBg,
                ),
                cardBg,
              );

        return MushafCard(
          paperColor: paperColor,
          // Full-width card to the line: no horizontal inset.
          margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 3),
          color: isActive ? bgColor : null,
          borderColor: isActive ? primary : null,
          onTap: () {
            context.pop();
            cubit.navigateToVerse(
              surahNumber: surahs[index].surahNumber,
              verseNumber: 1,
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                children: [
                  Text(
                    surahs[index].surahNumber.toArabicNums,
                    style: TextStyle(
                      fontFamily: AppConsts.uthmanic,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'surah${surahs[index].surahNumber.toString().padLeft(3, '0')}',
                        style: TextStyle(
                          fontFamily: 'SurahNames',
                          color: textColor,
                          fontSize: 30,
                          height: 1.0,
                        ),
                      ),
                      Text(
                        surahs[index].place,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: subTextColor,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'صفحة ${surahs[index].firstPage.toArabicNums}',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          color: subTextColor,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'الجزء ${surahs[index].juzNumber.toArabicNums}',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          color: subTextColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String handlePlaceOfRevelation(int index) {
    return getPlaceOfRevelation(index + 1) == 'Makkah' ? 'مكية' : 'مدنية';
  }
}
