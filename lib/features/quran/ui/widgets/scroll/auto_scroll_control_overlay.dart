import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'auto_scroll_speed_estimate.dart';

class AutoScrollControlOverlay extends StatelessWidget {
  final VoidCallback onPlay;
  final VoidCallback onStop;

  /// Height of one mushaf page in px, used for the time estimate
  /// (proposal #20). When null, it is derived from the screen width with
  /// the same formula FullQuranWidget uses for its page height.
  final double? pageHeight;

  const AutoScrollControlOverlay({
    super.key,
    required this.onPlay,
    required this.onStop,
    this.pageHeight,
  });

  double _pageHeight(BuildContext context) {
    final height = pageHeight ?? 0;
    if (height > 0) return height;
    final size = MediaQuery.of(context).size;
    final isLandscape = size.width > size.height;
    return isLandscape ? size.width * 1.95 : size.width * 1.85;
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<QuranCubit, QuranState>(
      builder: (context, state) {
        final cubit = context.read<QuranCubit>();

        // Use primary theme color (as in Wird)
        final themeColor = Theme.of(context).colorScheme.primary;

        // Proposal #20: the slider value as a real time estimate,
        // derived from the actual _onTick scroll rate
        // (see auto_scroll_speed_estimate.dart). Rebuilds with the
        // slider because this whole overlay is a BlocBuilder.
        final estimate = formatAutoScrollEstimate(
          speed: state.autoScrollSpeed,
          pageHeightPx: _pageHeight(context),
        );

        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 320.w, // Match the width constraints
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: themeColor.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(30),
                boxShadow: const [
                  BoxShadow(color: Colors.black45, blurRadius: 10),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          state.isAutoScrollPaused
                              ? Icons.play_arrow
                              : Icons.pause,
                          color: Colors.white,
                        ),
                        onPressed: () {
                          if (state.isAutoScrollPaused) {
                            onPlay();
                          } else {
                            cubit.setAutoScrollPaused(true);
                          }
                        },
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.0,
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 10.0,
                            ),
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6.0,
                            ),
                          ),
                          child: Slider(
                            value: state.autoScrollSpeed,
                            min: 0.5,
                            max: 5.0,
                            activeColor: Colors.white,
                            inactiveColor: Colors.white30,
                            onChanged: (val) {
                              cubit.setAutoScrollSpeed(val);
                            },
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white70),
                        onPressed: onStop,
                      ),
                    ],
                  ),
                  if (estimate.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        estimate,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
