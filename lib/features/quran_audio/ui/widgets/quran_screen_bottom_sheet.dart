import 'package:flutter/material.dart';
import '../../../../core/theme/app_tokens.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/screen_details.dart';
import 'package:ibad_al_rahmann/core/theme/app_styles.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';

import '../../data/surah_list.dart';
import '../../logic/quran_player/quran_player_cubit.dart';
import 'custom_audio_slider.dart';
import 'surah_player_controllers.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

class SurahOverlayPlayer extends StatelessWidget {
  const SurahOverlayPlayer({super.key, required this.reciter});
  final ReciterAudioModel reciter;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<QuranPlayerCubit>();
    // Metallic-gold frame (gradient, never flat brown) around a pure
    // black inner pill — same identity as the bottom bar/mini-player.
    return IntrinsicHeight(
      child: Container(
        width: context.screenWidth * .9,
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(36)),
          gradient: MetallicGold.gradient(),
          boxShadow: const [
            BoxShadow(
              color: AppTokens.frameAlphaStrong,
              blurRadius: 18,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(35)),
            color: AppTokens.black,
          ),
          child: IconTheme(
            data: const IconThemeData(color: AppTokens.goldBright),
            child: DefaultTextStyle(
              style: const TextStyle(color: AppTokens.cream),
              child: Column(
                children: [
                  Text(
                    'سورة ${quranSurahs[cubit.selectedSurah! - 1]}',
                    style: AppStyles.style26expo.copyWith(
                      color: AppTokens.goldBright,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    reciter.highlightSupport ==
                            ReciterHighlightSupport.wordByWord
                        ? '${cubit.currentReciterName!} • أصوات مقسمة كلمات وآيات'
                        : (reciter.hasSegments
                              ? '${cubit.currentReciterName!} • أصوات مقسمة آيات'
                              : '${cubit.currentReciterName!} • سورة كاملة'),
                    style: AppStyles.style20harmattan.copyWith(
                      color: AppTokens.goldCream,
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
      ),
    );
  }
}
