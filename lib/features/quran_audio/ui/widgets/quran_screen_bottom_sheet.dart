import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/screen_details.dart';
import 'package:ibad_al_rahmann/core/theme/app_styles.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';

import '../../data/surah_list.dart';
import '../../logic/quran_player/quran_player_cubit.dart';
import 'custom_audio_slider.dart';
import 'surah_player_controllers.dart';

class SurahOverlayPlayer extends StatelessWidget {
  const SurahOverlayPlayer({super.key, required this.reciter});
  final ReciterAudioModel reciter;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<QuranPlayerCubit>();
    const primaryColor = Color(0xFF171006);
    return IntrinsicHeight(
      child: Container(
        width: context.screenWidth * .85,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(80)),
          color: primaryColor,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 15,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: IconTheme(
          data: const IconThemeData(color: Color(0xFFE9CE85)),
          child: DefaultTextStyle(
            style: const TextStyle(color: Color(0xFFFFF6E3)),
            child: Column(
              children: [
                Text(
                  'سورة ${quranSurahs[cubit.selectedSurah! - 1]}',
                  style: AppStyles.style26expo.copyWith(
                    color: const Color(0xFFE9CE85),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  reciter.highlightSupport == ReciterHighlightSupport.wordByWord
                      ? '${cubit.currentReciterName!} • أصوات مقسمة كلمات وآيات'
                      : (reciter.hasSegments
                            ? '${cubit.currentReciterName!} • أصوات مقسمة آيات'
                            : '${cubit.currentReciterName!} • سورة كاملة'),
                  style: AppStyles.style20harmattan.copyWith(
                    color: const Color(0xFFF3E3B3),
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const CustomAudioSlider(),
                const SurahPlayerControllers(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
