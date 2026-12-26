import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/easy_page_scroll_physics.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/core/services/intro_service.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../../../core/helpers/extensions/screen_details.dart';

import '../widgets/core/quran_pages_list.dart';
import '../widgets/core/selected_mushaf_page_widget.dart';
import '../widgets/scroll/auto_scroll_control_overlay.dart';
import '../widgets/scroll/auto_scroll_engine.dart';
import '../widgets/scroll/mushaf_cutout_safe_area.dart';
import 'tablet_min_quran_bottom_section.dart';
import 'tablet_quran_top_bar.dart';

/// Tablet-optimized minimized Quran layout.
/// Uses the same SelectedMushafPageWidget as mobile but with tablet-appropriate
/// spacing, top bar, and bottom section.
class MinQuranTablet extends StatefulWidget {
  const MinQuranTablet({super.key, this.currentPage});
  final int? currentPage;

  @override
  State<MinQuranTablet> createState() => _MinQuranTabletState();
}

class _MinQuranTabletState extends State<MinQuranTablet>
    with SingleTickerProviderStateMixin {
  late final AutoScrollEngine _engine;
  int _currentIndex = 0;
  bool _wasAutoScrolling = false;
  bool _showAutoScrollMenu = false;
  Timer? _hideMenuTimer;
  double _savedFraction = 0;
  int _savedFractionPage = -1;

  void _startHideMenuTimer() {
    _hideMenuTimer?.cancel();
    _hideMenuTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !context.read<QuranCubit>().state.isAutoScrollPaused) {
        setState(() => _showAutoScrollMenu = false);
      }
    });
  }

  @override
  void dispose() {
    _hideMenuTimer?.cancel();
    _engine.dispose();
    super.dispose();
  }

  @override
  void initState() {
    _currentIndex = widget.currentPage ?? 0;
    _engine = AutoScrollEngine(
      vsync: this,
      onPageIndexChanged: (index) {
        _currentIndex = index;
        context.read<QuranCubit>().onQuranPageChanged(index);
        if (mounted) setState(() {});
      },
      onFinished: () {
        if (!mounted) return;
        context.read<QuranCubit>().setAutoScrollFinished(true);
        setState(() => _showAutoScrollMenu = true);
        _hideMenuTimer?.cancel();
      },
      onManualPause: () {
        if (!mounted) return;
        context.read<QuranCubit>().setAutoScrollPaused(true);
        setState(() => _showAutoScrollMenu = true);
        _hideMenuTimer?.cancel();
      },
      isAudioPlaying: () => context.read<VersePlayerCubit>().isPlaying,
    );
    if (widget.currentPage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<QuranCubit>().initControllers(widget.currentPage!);
        _showIntroIfNeeded();
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showIntroIfNeeded();
      });
    }
    super.initState();
  }

  void _showIntroIfNeeded() {
    if (!IntroService.hasShownDoubleTapIntro()) {
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          IntroService.showQuranIntro(context);
          IntroService.markDoubleTapIntroAsShown();
        }
      });
    }
  }

  Widget _pageItem(BuildContext context, int index, ThemeMode mode) {
    final quranState = context.watch<QuranCubit>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color effectivePaperColor =
        quranState.quranPaperColor ??
        (isDark ? Colors.black : const Color(0xfffffdf5));
    final isLight = effectivePaperColor.computeLuminance() > 0.15;
    final textColor = isLight ? Colors.black : Colors.white;
    return Container(
      margin: EdgeInsets.only(
        top: 15.h,
        bottom: 15.h,
        right: index.isEven ? 20.w : 0,
        left: index.isOdd ? 20.w : 0,
      ),
      decoration: BoxDecoration(
        color: effectivePaperColor,
        borderRadius: borderRadius(index),
        border: buildBorder(index, mode),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: SelectedMushafPageWidget(
        pageNumber: index + 1,
        showHeader: false,
        showPageNumber: false,
        paperColorOverride: effectivePaperColor,
        textColorOverride: textColor,
        isLandscape:
            MediaQuery.of(context).orientation == Orientation.landscape,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<QuranCubit, QuranState>(
      listener: (context, state) {
        _engine.secondsPerPage = state.autoScrollSecondsPerPage;
        if (state.currentPage != null) _currentIndex = state.currentPage!;
        if (state.isAutoScrolling != _wasAutoScrolling) {
          _wasAutoScrolling = state.isAutoScrolling;
          if (state.isAutoScrolling) {
            setState(() => _showAutoScrollMenu = true);
            _startHideMenuTimer();
            _engine.startAt(
              _currentIndex,
              fraction: _savedFractionPage == _currentIndex
                  ? _savedFraction
                  : 0,
            );
          } else {
            _savedFraction = _engine.pageFraction;
            _savedFractionPage = _currentIndex;
            _engine.stop();
            setState(() => _showAutoScrollMenu = false);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final controller = context.read<QuranCubit>().minQuranController;
              if (mounted && controller.hasClients) {
                controller.jumpToPage(_currentIndex);
              }
            });
          }
        } else if (state.isAutoScrolling) {
          _engine.setPaused(state.isAutoScrollPaused);
        }
      },
      child: BlocBuilder<ThemeCubit, ThemeState>(
        builder: (context, state) {
          final quranState = context.watch<QuranCubit>().state;
          return Container(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: MushafCutoutSafeArea(
              child: Stack(
                children: [
                  Column(
                    children: [
                      SafeArea(
                        bottom: false,
                        child: SizedBox(
                          height: context.isLandscape ? 85 : 140.h,
                          child: const TabletQuranTopBar(),
                        ),
                      ),
                      Expanded(
                        child: _TapListener(
                          onSingleTap: () {
                            if (quranState.isAutoScrolling) {
                              context.read<QuranCubit>().setAutoScrollPaused(
                                true,
                              );
                              setState(() => _showAutoScrollMenu = true);
                              _hideMenuTimer?.cancel();
                            } else {
                              context.read<VersePlayerCubit>().toggleUiOnly();
                            }
                          },
                          onDoubleTap: () {
                            if (!quranState.isAutoScrolling) {
                              context.read<QuranCubit>().changeLayout();
                            }
                          },
                          child: quranState.isAutoScrolling
                              ? LayoutBuilder(
                                  builder: (context, constraints) {
                                    final extent = autoScrollPageExtent(
                                      Size(
                                        constraints.maxWidth,
                                        constraints.maxHeight,
                                      ),
                                    );
                                    _engine.configure(
                                      extent: extent,
                                      itemCount: 604,
                                    );
                                    return _engine.wrap(
                                      ListView.builder(
                                        controller: _engine.controller,
                                        cacheExtent: constraints.maxHeight * 2,
                                        physics: const ClampingScrollPhysics(),
                                        itemCount: 604,
                                        itemExtent: extent,
                                        itemBuilder: (context, index) =>
                                            SizedBox(
                                              height: extent,
                                              child: _pageItem(
                                                context,
                                                index,
                                                state.mode,
                                              ),
                                            ),
                                      ),
                                    );
                                  },
                                )
                              : PageView.builder(
                                  physics: const EasyPageScrollPhysics(),
                                  allowImplicitScrolling: true,
                                  controller: context
                                      .read<QuranCubit>()
                                      .minQuranController,
                                  itemCount: 604,
                                  onPageChanged: (value) {
                                    _currentIndex = value;
                                    context
                                        .read<QuranCubit>()
                                        .onQuranPageChanged(value);
                                  },
                                  itemBuilder: (context, index) =>
                                      _pageItem(context, index, state.mode),
                                ),
                        ),
                      ),
                      SafeArea(
                        top: false,
                        child: Container(
                          color: Colors.transparent,
                          child: Builder(
                            builder: (context) {
                              final themeState = context
                                  .watch<ThemeCubit>()
                                  .state;
                              return Theme(
                                data: themeState.mode == ThemeMode.dark
                                    ? themeState.theme.dark
                                    : themeState.theme.light,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Container(
                                      height: context.isLandscape ? 80 : 100.h,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 40,
                                      ),
                                      child:
                                          const TabletMinQuranBottomSection(),
                                    ),
                                    if (!context.isLandscape)
                                      SizedBox(height: 12.h),
                                    const SizedBox(
                                      height:
                                          80, // Increased from 60 to accommodate the large star
                                      width: double.infinity,
                                      child: QuranPagesList(),
                                    ),
                                    if (!context.isLandscape)
                                      SizedBox(height: 20.h),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (quranState.isAutoScrolling && _showAutoScrollMenu)
                    Positioned(
                      bottom: 24,
                      left: 0,
                      right: 0,
                      child: AutoScrollControlOverlay(
                        paperColor: quranState.quranPaperColor,
                        currentPage: _currentIndex + 1,
                        totalPages: 604,
                        progress: _engine.progress,
                        onInteraction: () {
                          _hideMenuTimer?.cancel();
                          if (!context
                              .read<QuranCubit>()
                              .state
                              .isAutoScrollPaused) {
                            _startHideMenuTimer();
                          }
                        },
                        onPlay: () {
                          context.read<QuranCubit>().setAutoScrollPaused(false);
                          _startHideMenuTimer();
                        },
                        onPause: () {
                          context.read<QuranCubit>().setAutoScrollPaused(true);
                          _hideMenuTimer?.cancel();
                        },
                        onRestart: () {
                          final cubit = context.read<QuranCubit>();
                          cubit.setAutoScrollFinished(false);
                          cubit.setAutoScrollPaused(false);
                          _engine.restart();
                          _startHideMenuTimer();
                        },
                        onStop: () =>
                            context.read<QuranCubit>().stopAutoScroll(),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Border buildBorder(int index, ThemeMode mode) {
    Color borderColor = mode == ThemeMode.dark
        ? Colors.grey.shade800
        : Colors.grey.shade300;

    return Border(
      right: index.isOdd
          ? BorderSide(width: 2, color: borderColor)
          : BorderSide.none,
      left: index.isEven
          ? BorderSide(width: 2, color: borderColor)
          : BorderSide.none,
    );
  }

  BorderRadius borderRadius(int index) {
    return BorderRadius.horizontal(
      right: index.isEven
          ? const Radius.circular(16)
          : const Radius.circular(0),
      left: index.isOdd ? const Radius.circular(16) : const Radius.circular(0),
    );
  }
}

/// Detects taps / double-taps via raw pointer events so it doesn't
/// interfere with the [PageView] horizontal gesture arena.
class _TapListener extends StatefulWidget {
  final Widget child;
  final VoidCallback? onSingleTap;
  final VoidCallback? onDoubleTap;

  const _TapListener({required this.child, this.onSingleTap, this.onDoubleTap});

  @override
  State<_TapListener> createState() => _TapListenerState();
}

class _TapListenerState extends State<_TapListener> {
  Offset? _downPos;
  DateTime? _downTime;
  DateTime? _lastTap;
  Timer? _timer;

  static const double _maxDelta = 10.0;
  static const Duration _window = Duration(milliseconds: 300);
  static const Duration _delay = Duration(milliseconds: 320);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _downPos = e.localPosition;
        _downTime = DateTime.now();
      },
      onPointerUp: (e) {
        if (_downPos == null) return;
        final delta = (e.localPosition - _downPos!).distance;
        final downTime = _downTime;
        _downPos = null;
        _downTime = null;
        if (delta > _maxDelta) return;
        if (downTime != null &&
            DateTime.now().difference(downTime) >=
                const Duration(milliseconds: 500)) {
          _timer?.cancel();
          _lastTap = null;
          return;
        }

        final now = DateTime.now();
        if (_lastTap != null && now.difference(_lastTap!) < _window) {
          _timer?.cancel();
          _lastTap = null;
          widget.onDoubleTap?.call();
        } else {
          _lastTap = now;
          _timer?.cancel();
          _timer = Timer(_delay, () {
            if (mounted) widget.onSingleTap?.call();
          });
        }
      },
      child: widget.child,
    );
  }
}
