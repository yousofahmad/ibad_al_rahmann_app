import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';

import '../../../../core/app_constants.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/metallic_button.dart';
import '../../data/surah_list.dart';
import '../../logic/quran_player/quran_player_cubit.dart';
import '../quran_audio_screen.dart';

/// Persistent mini-player above the bottom navigation bar
/// (Yousef 2026-12-25): leaving the reciter page while a surah is
/// loaded keeps play/pause, next and close within reach; tapping the
/// bar returns to the reciter page. It lives in the home scaffold, so
/// pushed routes (including the reciter page itself, which has the
/// full player) naturally cover it.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<QuranPlayerCubit, QuranPlayerState>(
      buildWhen: (previous, current) => current is! SliderValueChanged,
      builder: (context, state) {
        final cubit = context.read<QuranPlayerCubit>();
        final surah = cubit.selectedSurah;
        final reciter = cubit.reciter;
        if (state is! QuranBottomSheetShowed ||
            surah == null ||
            reciter == null ||
            surah < 1 ||
            surah > quranSurahs.length) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Material(
            color: AppTokens.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => QuranAudioScreen(reciter: reciter),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  gradient: MetallicGold.gradient(),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [
                    BoxShadow(
                      color: AppTokens.blackAlpha66,
                      blurRadius: 16,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Container(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
                  decoration: BoxDecoration(
                    color: AppTokens.black,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'سورة ${quranSurahs[surah - 1]}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppTokens.goldBright,
                              ),
                            ),
                            Text(
                              cubit.currentReciterName ?? reciter.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: AppConsts.cairo,
                                fontSize: 12,
                                color: AppTokens.goldCream,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'السورة التالية',
                        iconSize: 26,
                        color: AppTokens.goldBright,
                        onPressed: surah >= 114
                            ? null
                            : () => cubit.playNextSurah(context),
                        // Next sits left of play in RTL and skip_* icons do
                        // not mirror: left-pointing glyph for next.
                        icon: const Icon(Icons.skip_previous_rounded),
                      ),
                      StreamBuilder<PlayerState>(
                        stream: cubit.player.playerStateStream,
                        builder: (context, snapshot) {
                          final playing = snapshot.data?.playing ?? false;
                          final processing = snapshot.data?.processingState;
                          if (processing == ProcessingState.loading ||
                              processing == ProcessingState.buffering) {
                            return const SizedBox(
                              width: 48,
                              height: 48,
                              child: Padding(
                                padding: EdgeInsets.all(12),
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: AppTokens.goldBright,
                                ),
                              ),
                            );
                          }
                          return IconButton(
                            tooltip: playing ? 'إيقاف مؤقت' : 'تشغيل',
                            iconSize: 34,
                            color: AppTokens.goldBright,
                            onPressed: cubit.handlePlayPause,
                            icon: Icon(
                              playing
                                  ? Icons.pause_circle_filled_rounded
                                  : Icons.play_circle_filled_rounded,
                            ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: 'إغلاق المشغل',
                        iconSize: 22,
                        color: AppTokens.goldCream,
                        onPressed: cubit.stopAndClear,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
