import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:zoom_tap_animation/zoom_tap_animation.dart';

import '../../logic/quran_player/quran_player_cubit.dart';
import '../../../../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

class SurahPlayerControllers extends StatelessWidget {
  const SurahPlayerControllers({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 6,
      children: [
        // Right = previous, left = next (RTL logic everywhere).
        // skip_* icons do not mirror, so the previous button on the
        // right carries the right-pointing glyph and vice versa.
        IconButton(
          iconSize: 40,
          tooltip: 'السورة السابقة',
          onPressed: () async {
            context.read<QuranPlayerCubit>().playPreviousSurah(context);
          },
          icon: const Icon(Icons.skip_next_rounded),
        ),
        ZoomTapAnimation(
          onTap: () async {
            context.read<QuranPlayerCubit>().handlePlayPause();
          },
          child: BlocBuilder<QuranPlayerCubit, QuranPlayerState>(
            buildWhen: (previous, current) {
              return current is! SliderValueChanged;
            },
            builder: (context, state) {
              return StreamBuilder<PlayerState>(
                stream: context
                    .read<QuranPlayerCubit>()
                    .player
                    .playerStateStream,
                builder: (context, snapshot) {
                  final playerState = snapshot.data;
                  final processingState = playerState?.processingState;
                  final isPlaying = playerState?.playing ?? false;

                  if (processingState == ProcessingState.loading ||
                      processingState == ProcessingState.buffering) {
                    return Container(
                      margin: const EdgeInsets.all(8.0),
                      width: 34,
                      height: 34,
                      child: const CircularProgressIndicator(
                        strokeWidth: 3,
                        color: AppTokens.goldBright,
                      ),
                    );
                  }

                  return Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: MetallicGold.gradient(),
                      boxShadow: const [
                        BoxShadow(
                          color: AppTokens.frameAlpha,
                          blurRadius: 14,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Icon(
                      !isPlaying
                          ? CupertinoIcons.play_fill
                          : CupertinoIcons.pause_fill,
                      size: 30,
                      color: AppTokens.inkOnGold,
                    ),
                  );
                },
              );
            },
          ),
        ),
        IconButton(
          iconSize: 40,
          tooltip: 'السورة التالية',
          onPressed: () async {
            context.read<QuranPlayerCubit>().playNextSurah(context);
          },
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        IconButton(
          iconSize: 32,
          onPressed: () => context.read<QuranPlayerCubit>().stopAndClear(),
          icon: const Icon(Icons.close_rounded, color: AppTokens.goldCream),
        ),
      ],
    );
  }
}
