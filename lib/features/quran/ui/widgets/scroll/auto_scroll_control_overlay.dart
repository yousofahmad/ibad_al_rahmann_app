import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';

import 'auto_scroll_engine.dart';
import 'auto_scroll_speed_estimate.dart';

/// The one auto-scroll control bar for every reader (full Mushaf,
/// wird/Kahf, tablet): play/pause, slower/faster step buttons,
/// logarithmic speed slider with an Arabic estimate, page + progress,
/// close, and a clear end state with restart (and wird completion
/// when the host provides it). Colours follow the Mushaf paper/theme.
class AutoScrollControlOverlay extends StatelessWidget {
  final VoidCallback onPlay;
  final VoidCallback onPause;
  final VoidCallback onStop;
  final VoidCallback onRestart;

  /// Called on any touch of the bar so the host resets its hide timer;
  /// the bar never disappears while the speed is being adjusted.
  final VoidCallback? onInteraction;

  /// Wird/Kahf completion action shown at the end, when provided.
  final VoidCallback? onCompletion;
  final String completionLabel;

  final Color? paperColor;

  /// 1-based page label parts, e.g. page 12 of 20.
  final int currentPage;
  final int totalPages;
  final ValueListenable<double>? progress;

  const AutoScrollControlOverlay({
    super.key,
    required this.onPlay,
    required this.onPause,
    required this.onStop,
    required this.onRestart,
    this.onInteraction,
    this.onCompletion,
    this.completionLabel = 'أتممت القراءة',
    this.paperColor,
    this.currentPage = 1,
    this.totalPages = 1,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<QuranCubit, QuranState>(
      builder: (context, state) {
        final cubit = context.read<QuranCubit>();
        final bg = QuranColors.autoScrollBg(paperColor);
        final fg = QuranColors.autoScrollContent(paperColor);
        final accent = Theme.of(context).colorScheme.primary;
        final seconds = state.autoScrollSecondsPerPage;
        final finished = state.autoScrollFinished;

        void interact() => onInteraction?.call();

        return Material(
          type: MaterialType.transparency,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: accent.withValues(alpha: 0.55)),
                  boxShadow: const [
                    BoxShadow(color: Colors.black45, blurRadius: 12),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (finished)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: Text(
                          'وصلت لآخر صفحة',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: fg,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: finished
                              ? 'من الأول'
                              : (state.isAutoScrollPaused
                                    ? 'تشغيل'
                                    : 'إيقاف مؤقت'),
                          iconSize: 30,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(
                            finished
                                ? Icons.replay_rounded
                                : (state.isAutoScrollPaused
                                      ? Icons.play_arrow_rounded
                                      : Icons.pause_rounded),
                            color: fg,
                          ),
                          onPressed: () {
                            interact();
                            if (finished) {
                              onRestart();
                            } else if (state.isAutoScrollPaused) {
                              onPlay();
                            } else {
                              onPause();
                            }
                          },
                        ),
                        IconButton(
                          tooltip: 'أبطأ',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(Icons.remove_rounded, color: fg),
                          onPressed: () {
                            interact();
                            cubit.setAutoScrollSecondsPerPage(
                              AutoScrollSpeed.stepped(seconds, faster: false),
                            );
                          },
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 14,
                              ),
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 9,
                              ),
                            ),
                            child: Slider(
                              value: AutoScrollSpeed.sliderForSeconds(seconds),
                              min: 0,
                              max: 1,
                              activeColor: accent,
                              inactiveColor: fg.withValues(alpha: 0.3),
                              onChangeStart: (_) => interact(),
                              onChanged: (value) {
                                interact();
                                cubit.setAutoScrollSecondsPerPage(
                                  AutoScrollSpeed.secondsForSlider(value),
                                );
                              },
                              onChangeEnd: (_) => interact(),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'أسرع',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(Icons.add_rounded, color: fg),
                          onPressed: () {
                            interact();
                            cubit.setAutoScrollSecondsPerPage(
                              AutoScrollSpeed.stepped(seconds, faster: true),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'إغلاق',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(Icons.close_rounded, color: fg),
                          onPressed: onStop,
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        formatAutoScrollEstimate(secondsPerPage: seconds),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: fg,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: progress == null
                              ? const SizedBox.shrink()
                              : ValueListenableBuilder<double>(
                                  valueListenable: progress!,
                                  builder: (context, value, _) => ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: value.clamp(0.0, 1.0),
                                      minHeight: 5,
                                      backgroundColor: fg.withValues(
                                        alpha: 0.18,
                                      ),
                                      valueColor: AlwaysStoppedAnimation(
                                        accent,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'صفحة ${currentPage.toArabicNums} من ${totalPages.toArabicNums}',
                          style: TextStyle(color: fg, fontSize: 13),
                        ),
                      ],
                    ),
                    if (finished && onCompletion != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: onCompletion,
                            child: Text(completionLabel),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
