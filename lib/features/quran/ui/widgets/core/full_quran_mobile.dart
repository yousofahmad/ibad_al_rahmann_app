import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/easy_page_scroll_physics.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';

import 'package:ibad_al_rahmann/core/services/intro_service.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import '../menus/single_tap_menu.dart';
import '../scroll/auto_scroll_control_overlay.dart';
import '../scroll/auto_scroll_engine.dart';
import '../scroll/mushaf_cutout_safe_area.dart';

import './selected_mushaf_page_widget.dart';

class FullQuranWidget extends StatefulWidget {
  const FullQuranWidget({super.key, this.currentPage});
  final int? currentPage;

  @override
  State<FullQuranWidget> createState() => _FullQuranWidgetState();
}

class _FullQuranWidgetState extends State<FullQuranWidget>
    with SingleTickerProviderStateMixin {
  // Proposal #19: the page position has one source of truth — the
  // repo-owned controller (QuranCubit.fullQuranController), shared with
  // the landscape layout and driven by the repo's queued sync. This
  // widget must never dispose or recreate it; the repo owns its
  // lifecycle (QuranCubit.close() does not dispose it either).
  late PageController _pageController;
  late final AutoScrollEngine _engine;
  int _currentIndex = 0;
  bool _showOverlays = false;
  bool _showAutoScrollMenu = false;
  Timer? _hideMenuTimer;
  bool _wasAutoScrolling = false;

  /// Exact mid-page position saved when auto-scroll stops, so
  /// restarting on the same page resumes where reading left off.
  double _savedFraction = 0;
  int _savedFractionPage = -1;

  @override
  void initState() {
    // #19: fall back to the repo controller's initial page (the cached
    // page) when the caller passes no explicit page, so _currentIndex
    // always matches what the PageView will actually show.
    _pageController = context.read<QuranCubit>().fullQuranController;
    _currentIndex = widget.currentPage ?? _pageController.initialPage;
    _engine = AutoScrollEngine(
      vsync: this,
      onPageIndexChanged: (index) {
        _currentIndex = index;
        if (mounted) {
          context.read<QuranCubit>().onQuranPageChanged(index);
          setState(() {});
        }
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

    // Start in immersive mode (status bar hidden) as it's full Mushaf view by default.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    super.initState();
    _showIntroIfNeeded();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = context.read<QuranCubit>().state;
      // #19: if the caller passed an explicit page that differs from the
      // repo controller's page (e.g. a fresh mount after a layout
      // switch), sync it once mounted instead of recreating a controller.
      if (!state.isAutoScrolling &&
          widget.currentPage != null &&
          _pageController.hasClients &&
          (_pageController.page?.round() ?? _pageController.initialPage) !=
              _currentIndex) {
        _pageController.jumpToPage(_currentIndex);
      }
      if (state.isAutoScrolling) {
        _wasAutoScrolling = true;
        _engine.secondsPerPage = state.autoScrollSecondsPerPage;
        setState(() {
          _showAutoScrollMenu = true;
          _showOverlays = false;
        });
        if (!state.isAutoScrollPaused) _startHideMenuTimer();
        _engine.startAt(_currentIndex);
        if (state.isAutoScrollPaused) _engine.setPaused(true);
      }
    });
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _hideMenuTimer?.cancel();
    // #19: _pageController is repo-owned — never dispose it here.
    _engine.dispose();
    super.dispose();
  }

  void _startHideMenuTimer() {
    _hideMenuTimer?.cancel();
    _hideMenuTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !context.read<QuranCubit>().state.isAutoScrollPaused) {
        setState(() => _showAutoScrollMenu = false);
      }
    });
  }

  void _showIntroIfNeeded() {
    if (!IntroService.hasShownDoubleTapIntro()) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          IntroService.showQuranIntro(context);
        }
      });
    }
  }

  void _toggleOverlays() {
    setState(() {
      _showOverlays = !_showOverlays;
      if (_showOverlays) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        final playerCubit = context.read<VersePlayerCubit>();
        if (playerCubit.currnetVerse != null) {
          playerCubit.showPlayer();
        }
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasAudioSession = context.select(
      (VersePlayerCubit cubit) => cubit.hasAudioSession,
    );
    return BlocConsumer<QuranCubit, QuranState>(
      listener: (context, state) {
        _engine.secondsPerPage = state.autoScrollSecondsPerPage;
        if (state.currentPage != null && state.currentPage != _currentIndex) {
          _currentIndex = state.currentPage!;
          if (state.isAutoScrolling) {
            // External navigation during auto-scroll moves the list.
            _engine.startAt(_currentIndex);
            if (state.isAutoScrollPaused) _engine.setPaused(true);
          } else if (_pageController.hasClients) {
            _pageController.jumpToPage(_currentIndex);
          }
        }
        if (state.isAutoScrolling != _wasAutoScrolling) {
          _wasAutoScrolling = state.isAutoScrolling;
          if (state.isAutoScrolling) {
            setState(() {
              _showAutoScrollMenu = true;
              _showOverlays = false;
            });
            SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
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
              if (mounted && _pageController.hasClients) {
                _pageController.jumpToPage(_currentIndex);
              }
            });
          }
        } else if (state.isAutoScrolling) {
          _engine.setPaused(state.isAutoScrollPaused);
        }
      },
      builder: (context, state) {
        final paperColorOverride = state.quranPaperColor;
        final scaffoldBg =
            paperColorOverride ?? Theme.of(context).scaffoldBackgroundColor;
        final isActuallyDark = scaffoldBg.computeLuminance() < 0.5;
        final textColor = isActuallyDark ? Colors.white : Colors.black;
        final isLandscape =
            MediaQuery.of(context).orientation == Orientation.landscape;

        return ColoredBox(
          color: scaffoldBg,
          child: MushafCutoutSafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewport = Size(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );
                final extent = autoScrollPageExtent(viewport);
                _engine.configure(extent: extent, itemCount: 604);
                return Stack(
                  children: [
                    _TapListener(
                      onSingleTap: () {
                        final playerCubit = context.read<VersePlayerCubit>();
                        if (playerCubit.hasAudioSession) {
                          setState(() => _showOverlays = false);
                          playerCubit.toggleUiOnly();
                        } else if (state.isAutoScrolling) {
                          context.read<QuranCubit>().setAutoScrollPaused(true);
                          setState(() => _showAutoScrollMenu = true);
                          _hideMenuTimer?.cancel();
                        } else {
                          _toggleOverlays();
                        }
                      },
                      onDoubleTap: () {
                        context.read<QuranCubit>().changeLayout();
                      },
                      child: state.isAutoScrolling
                          ? _engine.wrap(
                              ListView.builder(
                                controller: _engine.controller,
                                scrollDirection: Axis.vertical,
                                cacheExtent: viewport.height * 2,
                                physics: const ClampingScrollPhysics(),
                                itemCount: 604,
                                itemExtent: extent,
                                itemBuilder: (context, index) {
                                  return SizedBox(
                                    height: extent,
                                    child: SelectedMushafPageWidget(
                                      pageNumber: index + 1,
                                      isZoomEnabled: false,
                                      textColorOverride: textColor,
                                      paperColorOverride: state.quranPaperColor,
                                      isSeamlessScroll: true,
                                      isLandscape: isLandscape,
                                    ),
                                  );
                                },
                              ),
                            )
                          : PageView.builder(
                              allowImplicitScrolling: true,
                              controller: _pageController,
                              physics: const BouncingScrollPhysics(
                                parent: EasyPageScrollPhysics(),
                              ),
                              pageSnapping: true,
                              itemCount: 604,
                              onPageChanged: (value) {
                                if (value != _currentIndex) {
                                  _currentIndex = value;
                                  context.read<QuranCubit>().onQuranPageChanged(
                                    value,
                                  );
                                }
                              },
                              itemBuilder: (context, index) {
                                return SelectedMushafPageWidget(
                                  pageNumber: index + 1,
                                  isZoomEnabled: true,
                                  textColorOverride: textColor,
                                  paperColorOverride: state.quranPaperColor,
                                  isLandscape: isLandscape,
                                );
                              },
                            ),
                    ),
                    if (_showOverlays &&
                        !state.isAutoScrolling &&
                        !hasAudioSession)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: PageActionBar(
                              pageNumber: _currentIndex + 1,
                              onDismiss: _toggleOverlays,
                            ),
                          ),
                        ),
                      ),
                    if (state.isAutoScrolling && _showAutoScrollMenu)
                      Positioned(
                        bottom: 24,
                        left: 0,
                        right: 0,
                        child: AutoScrollControlOverlay(
                          paperColor: state.quranPaperColor,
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
                            context.read<QuranCubit>().setAutoScrollPaused(
                              false,
                            );
                            _startHideMenuTimer();
                          },
                          onPause: () {
                            context.read<QuranCubit>().setAutoScrollPaused(
                              true,
                            );
                            _hideMenuTimer?.cancel();
                          },
                          onRestart: () {
                            final cubit = context.read<QuranCubit>();
                            cubit.setAutoScrollFinished(false);
                            cubit.setAutoScrollPaused(false);
                            _engine.restart();
                            _startHideMenuTimer();
                          },
                          onStop: () {
                            context.read<QuranCubit>().stopAutoScroll();
                            SystemChrome.setEnabledSystemUIMode(
                              SystemUiMode.edgeToEdge,
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _TapListener extends StatefulWidget {
  final Widget child;
  final VoidCallback? onSingleTap;
  final VoidCallback? onDoubleTap;

  const _TapListener({required this.child, this.onSingleTap, this.onDoubleTap});

  @override
  State<_TapListener> createState() => _TapListenerState();
}

class _TapListenerState extends State<_TapListener> {
  Offset? _downPosition;
  DateTime? _downTime;
  DateTime? _lastTapTime;
  Timer? _singleTapTimer;

  static const double _maxMoveDelta = 10.0;
  static const Duration _doubleTapWindow = Duration(milliseconds: 300);
  static const Duration _singleTapDelay = Duration(milliseconds: 280);

  @override
  void dispose() {
    _singleTapTimer?.cancel();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent e) {
    _downPosition = e.localPosition;
    _downTime = DateTime.now();
  }

  void _onPointerUp(PointerUpEvent e) {
    if (_downPosition == null) return;
    final delta = (e.localPosition - _downPosition!).distance;
    if (delta > _maxMoveDelta) {
      _downPosition = null;
      return;
    }
    final downTime = _downTime;
    _downPosition = null;
    _downTime = null;
    if (downTime != null &&
        DateTime.now().difference(downTime) >=
            const Duration(milliseconds: 500)) {
      _singleTapTimer?.cancel();
      _lastTapTime = null;
      return;
    }

    final now = DateTime.now();
    if (_lastTapTime != null &&
        now.difference(_lastTapTime!) < _doubleTapWindow) {
      _singleTapTimer?.cancel();
      _lastTapTime = null;
      widget.onDoubleTap?.call();
    } else {
      _lastTapTime = now;
      _singleTapTimer?.cancel();
      _singleTapTimer = Timer(_singleTapDelay, () {
        if (mounted) widget.onSingleTap?.call();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerUp,
      child: widget.child,
    );
  }
}
