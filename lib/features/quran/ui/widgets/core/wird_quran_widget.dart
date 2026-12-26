import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/easy_page_scroll_physics.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/core/services/intro_service.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/wird/bloc/khatma_cubit.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/features/wird/services/wird_completion_service.dart';
import 'package:ibad_al_rahmann/features/wird/ui/delayed_completion_button.dart';

import '../../../../../core/app_constants.dart';
import '../menus/single_tap_menu.dart';
import '../scroll/auto_scroll_control_overlay.dart';
import '../scroll/auto_scroll_engine.dart';
import '../scroll/mushaf_cutout_safe_area.dart';
import 'selected_mushaf_page_widget.dart';

class WirdQuranWidget extends StatefulWidget {
  final int? targetStartPage;
  final int? targetEndPage;

  const WirdQuranWidget({super.key, this.targetStartPage, this.targetEndPage});

  @override
  State<WirdQuranWidget> createState() => _WirdQuranWidgetState();
}

class _WirdQuranWidgetState extends State<WirdQuranWidget>
    with TickerProviderStateMixin {
  late PageController _controller;
  late final AutoScrollEngine _engine;
  int _currentIndex = 0;
  int _itemCount = 0;
  bool _showOverlays = true;
  bool _showMenu = false;
  bool _showAutoScrollMenu = false;
  Timer? _hideMenuTimer;
  bool _wasAutoScrolling = false;
  double _savedFraction = 0;
  int _savedFractionPage = -1;
  // Proposal #21 (UX side of P1-10): disables the "الورد التالي" button
  // with a spinner while the completion write lands.
  bool _isSavingNextWird = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = (widget.targetStartPage ?? 1) - 1;
    _controller = PageController(initialPage: 0);
    _engine = AutoScrollEngine(
      vsync: this,
      onPageIndexChanged: (relative) {
        final state = context.read<QuranCubit>().state;
        final start = state.wirdStartPage ?? widget.targetStartPage ?? 1;
        _currentIndex = relative + (start - 1);
        context.read<QuranCubit>().onQuranPageChanged(_currentIndex);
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      IntroService.showWirdIntroOnce(context);
      final state = context.read<QuranCubit>().state;
      if (state.isAutoScrolling) {
        _wasAutoScrolling = true;
        _engine.secondsPerPage = state.autoScrollSecondsPerPage;
        setState(() {
          _showOverlays = false;
          _showAutoScrollMenu = true;
        });
        _engine.startAt(_relativeIndex(state));
        if (state.isAutoScrollPaused) {
          _engine.setPaused(true);
        } else {
          _startHideMenuTimer();
        }
      }
    });
  }

  /// Current page as an index relative to this wird's first page.
  int _relativeIndex(QuranState state) {
    final start = state.wirdStartPage ?? widget.targetStartPage ?? 1;
    return (_currentIndex - (start - 1)).clamp(
      0,
      _itemCount > 0 ? _itemCount - 1 : 0,
    );
  }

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
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _controller.dispose();
    _engine.dispose();
    _hideMenuTimer?.cancel();
    super.dispose();
  }

  void _toggleMenu() {
    final playerCubit = context.read<VersePlayerCubit>();
    if (playerCubit.hasAudioSession) {
      setState(() => _showMenu = false);
      playerCubit.toggleUiOnly();
      return;
    }
    setState(() {
      _showMenu = !_showMenu;
      _showOverlays = !_showMenu;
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

  bool _hasInitializedWirdPage = false;

  @override
  Widget build(BuildContext context) {
    final hasAudioSession = context.select(
      (VersePlayerCubit cubit) => cubit.hasAudioSession,
    );

    return MultiBlocListener(
      listeners: [
        BlocListener<VersePlayerCubit, VersePlayerState>(
          listenWhen: (previous, current) =>
              previous.showed != current.showed && current.showed,
          listener: (context, playerState) {
            if (_showOverlays) {
              setState(() {
                _showMenu = false;
                _showOverlays = false;
                SystemChrome.setEnabledSystemUIMode(
                  SystemUiMode.immersiveSticky,
                );
              });
            }
          },
        ),
        BlocListener<QuranCubit, QuranState>(
          listener: (context, state) {
            _engine.secondsPerPage = state.autoScrollSecondsPerPage;
            if (state.isAutoScrolling != _wasAutoScrolling) {
              _wasAutoScrolling = state.isAutoScrolling;
              if (state.isAutoScrolling) {
                setState(() {
                  _showOverlays = false;
                  _showMenu = false;
                  _showAutoScrollMenu = true;
                });
                _startHideMenuTimer();
                _engine.startAt(
                  _relativeIndex(state),
                  fraction: _savedFractionPage == _currentIndex
                      ? _savedFraction
                      : 0,
                );
              } else {
                _savedFraction = _engine.pageFraction;
                _savedFractionPage = _currentIndex;
                _engine.stop();
                setState(() {
                  _showAutoScrollMenu = false;
                  _showOverlays = true;
                });
                final relative = _relativeIndex(state);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _controller.hasClients) {
                    _controller.jumpToPage(relative);
                  }
                });
              }
            } else if (state.isAutoScrolling) {
              _engine.setPaused(state.isAutoScrollPaused);
            }
            final pageIndex = state.currentPage;
            if (pageIndex == null || _itemCount <= 0) return;
            final start = state.wirdStartPage ?? widget.targetStartPage ?? 1;
            final end = state.targetEndPage ?? widget.targetEndPage ?? start;
            // An audio session may continue beyond a wird, but its reader must
            // never navigate outside the configured wird/Kahf page range.
            if (pageIndex < start - 1 || pageIndex >= end) return;
            if (!_hasInitializedWirdPage || pageIndex != _currentIndex) {
              _hasInitializedWirdPage = true;
              _currentIndex = pageIndex;
              final relative = pageIndex - (start - 1);
              if (!state.isAutoScrolling && _controller.hasClients) {
                _controller.jumpToPage(relative);
              } else if (state.isAutoScrolling) {
                _engine.startAt(relative);
                if (state.isAutoScrollPaused) _engine.setPaused(true);
              }
            }
          },
        ),
      ],
      child: BlocBuilder<QuranCubit, QuranState>(
        builder: (context, state) {
          final start = state.wirdStartPage ?? widget.targetStartPage ?? 1;
          final end = state.targetEndPage ?? widget.targetEndPage ?? start;
          _itemCount = end - start + 1;

          final bool isFullLayout = state.layout == QuranLayout.full;

          final Color? savedColor = state.isWirdMode
              ? state.wirdPaperColor
              : (state.isKahfMode ? state.kahfPaperColor : null);

          final scaffoldBg =
              savedColor ?? Theme.of(context).scaffoldBackgroundColor;
          final isActuallyDark = scaffoldBg.computeLuminance() < 0.5;
          final textColor = isActuallyDark ? Colors.white : Colors.black;

          // Bars use primary color for consistency (Blue, Cyan, etc.)
          final Color barBg = Theme.of(context).primaryColor;
          final Color onBar = Theme.of(context).colorScheme.onPrimary;

          final isLandscape =
              MediaQuery.of(context).orientation == Orientation.landscape;

          return Scaffold(
            backgroundColor: scaffoldBg,
            body: MushafCutoutSafeArea(
              child: GestureDetector(
                onTap: () {
                  if (state.isAutoScrolling) {
                    context.read<QuranCubit>().setAutoScrollPaused(true);
                    setState(() => _showAutoScrollMenu = true);
                    _hideMenuTimer?.cancel();
                  } else {
                    _toggleMenu();
                  }
                },
                onDoubleTap: () {
                  if (!state.isAutoScrolling) {
                    context.read<QuranCubit>().changeLayout();
                  }
                },
                child: Stack(
                  children: [
                    Column(
                      children: [
                        // Top Bar
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          height: _showOverlays ? null : 0,
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 200),
                            opacity: _showOverlays ? 1.0 : 0.0,
                            child: Container(
                              padding: EdgeInsets.only(
                                top: 10.h + MediaQuery.of(context).padding.top,
                                bottom: 10.h,
                                left: 20.w,
                                right: 20.w,
                              ),
                              decoration: BoxDecoration(
                                color: barBg,
                                border: Border(
                                  bottom: BorderSide(
                                    color: onBar.withValues(alpha: 0.1),
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  GestureDetector(
                                    onTap: () => Navigator.pop(context),
                                    child: Icon(
                                      Icons.close,
                                      color: onBar,
                                      size: 24.sp,
                                    ),
                                  ),
                                  SizedBox(width: 15.w),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        state.isKahfMode
                                            ? "سورة الكهف"
                                            : (state.isWirdMode
                                                  ? "الورد اليومي"
                                                  : "مصحف الورد"),
                                        style: TextStyle(
                                          fontFamily: AppConsts.expoArabic,
                                          fontSize: 14.sp,
                                          fontWeight: FontWeight.bold,
                                          color: onBar,
                                        ),
                                      ),
                                      Text(
                                        "من صـ ${start.toArabicNums} إلى ${end.toArabicNums}",
                                        style: TextStyle(
                                          fontFamily: AppConsts.cairo,
                                          fontSize: 10.sp,
                                          color: onBar.withValues(alpha: 0.7),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: Icon(
                                      Icons.info_outline_rounded,
                                      color: onBar,
                                    ),
                                    onPressed: () =>
                                        IntroService.showQuranIntro(context),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      Icons.palette_outlined,
                                      color: onBar,
                                    ),
                                    onPressed: () =>
                                        PageActionBar.showColorPalette(context),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Quran Pages
                        Expanded(
                          child: (!state.isAutoScrolling)
                              ? PageView.builder(
                                  allowImplicitScrolling: true,
                                  controller: _controller,
                                  physics: const BouncingScrollPhysics(
                                    parent: EasyPageScrollPhysics(),
                                  ),
                                  itemCount: _itemCount,
                                  reverse: false,
                                  onPageChanged: (relativeIndex) {
                                    final newAbsoluteIndex =
                                        relativeIndex + (start - 1);
                                    if (newAbsoluteIndex != _currentIndex) {
                                      _currentIndex = newAbsoluteIndex;
                                      context
                                          .read<QuranCubit>()
                                          .onQuranPageChanged(_currentIndex);
                                      setState(() {});
                                    }
                                  },
                                  itemBuilder: (context, relativeIndex) {
                                    final realPageIndex =
                                        relativeIndex + (start - 1);
                                    return SelectedMushafPageWidget(
                                      pageNumber: realPageIndex + 1,
                                      isZoomEnabled: true,
                                      showHeader: isFullLayout,
                                      showPageNumber: isFullLayout,
                                      textColorOverride: textColor,
                                      paperColorOverride: savedColor,
                                      isLandscape: isLandscape,
                                      startSuraNumber: state.isKahfMode
                                          ? 18
                                          : null,
                                      startAyah: state.isKahfMode ? 1 : null,
                                      endSuraNumber: state.isKahfMode
                                          ? 18
                                          : null,
                                      endAyah: state.isKahfMode ? 110 : null,
                                    );
                                  },
                                )
                              : LayoutBuilder(
                                  builder: (context, constraints) {
                                    final extent = autoScrollPageExtent(
                                      Size(
                                        constraints.maxWidth,
                                        constraints.maxHeight,
                                      ),
                                    );
                                    _engine.configure(
                                      extent: extent,
                                      itemCount: _itemCount,
                                    );
                                    return _engine.wrap(
                                      ListView.builder(
                                        controller: _engine.controller,
                                        scrollDirection: Axis.vertical,
                                        cacheExtent: constraints.maxHeight * 2,
                                        physics: const ClampingScrollPhysics(),
                                        itemCount: _itemCount,
                                        itemExtent: extent,
                                        itemBuilder: (context, index) {
                                          final realPageIndex =
                                              index + (start - 1);
                                          return SizedBox(
                                            height: extent,
                                            child: SelectedMushafPageWidget(
                                              key: ValueKey(
                                                'vertical_${realPageIndex + 1}',
                                              ),
                                              pageNumber: realPageIndex + 1,
                                              showHeader: isFullLayout,
                                              showPageNumber: isFullLayout,
                                              isZoomEnabled: false,
                                              textColorOverride: textColor,
                                              paperColorOverride: savedColor,
                                              isSeamlessScroll: true,
                                              isLandscape: isLandscape,
                                              startSuraNumber: state.isKahfMode
                                                  ? 18
                                                  : null,
                                              startAyah: state.isKahfMode
                                                  ? 1
                                                  : null,
                                              endSuraNumber: state.isKahfMode
                                                  ? 18
                                                  : null,
                                              endAyah: state.isKahfMode
                                                  ? 110
                                                  : null,
                                            ),
                                          );
                                        },
                                      ),
                                    );
                                  },
                                ),
                        ),
                        // Bottom Bar
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          height: _showOverlays ? null : 0,
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 200),
                            opacity: _showOverlays ? 1.0 : 0.0,
                            child: Container(
                              padding:
                                  EdgeInsets.symmetric(
                                    horizontal: 20.w,
                                    vertical: 12.h,
                                  ).copyWith(
                                    bottom:
                                        12.h +
                                        MediaQuery.of(context).padding.bottom,
                                  ),
                              decoration: BoxDecoration(
                                color: barBg,
                                border: Border(
                                  top: BorderSide(
                                    color: onBar.withValues(alpha: 0.1),
                                  ),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: _itemCount > 1
                                                ? (((_controller.hasClients
                                                          ? _controller.page ??
                                                                0
                                                          : _currentIndex -
                                                                (start - 1))) /
                                                      (_itemCount - 1))
                                                : 1.0,
                                            backgroundColor: onBar.withValues(
                                              alpha: 0.1,
                                            ),
                                            valueColor: AlwaysStoppedAnimation(
                                              onBar,
                                            ),
                                            minHeight: 6,
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: 10.w),
                                      Text(
                                        "${((_controller.hasClients ? (_controller.page?.round() ?? 0) : _currentIndex - (start - 1)) + 1).toArabicNums} / ${_itemCount.toArabicNums}",
                                        style: TextStyle(
                                          color: onBar,
                                          fontSize: 12.sp,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (state.isKahfMode ||
                                      (state.isWirdMode &&
                                          state.khatmaId != null &&
                                          state.wirdIndex != null))
                                    Padding(
                                      padding: EdgeInsets.only(top: 8.h),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: DelayedCompletionButton(
                                              onPressed: () async {
                                                await WirdCompletionService.complete(
                                                  context: context,
                                                  isKahfMode: state.isKahfMode,
                                                  isWirdMode: state.isWirdMode,
                                                  khatmaId: state.khatmaId,
                                                  wirdIndex: state.wirdIndex,
                                                );
                                                if (!context.mounted) return;
                                                await GoldPopup.show(
                                                  context,
                                                  title: 'تقبل الله طاعتكم',
                                                  message:
                                                      'أتممت القراءة بنجاح، تقبل الله منا ومنكم صالح الأعمال.',
                                                  variant: GoldPopupVariant
                                                      .celebration,
                                                  icon: Icons
                                                      .check_circle_rounded,
                                                );
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          BlocBuilder<KhatmaCubit, KhatmaState>(
                                            builder: (context, khatmaState) {
                                              final nextWird = context
                                                  .read<KhatmaCubit>()
                                                  .getNextWird(state.khatmaId!);
                                              if (nextWird == null) {
                                                return const SizedBox.shrink();
                                              }

                                              return Expanded(
                                                child: ElevatedButton(
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: Colors
                                                        .white
                                                        .withAlpha(40),
                                                    foregroundColor: onBar,
                                                    elevation: 0,
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                      side: BorderSide(
                                                        color: onBar,
                                                        width: 1,
                                                      ),
                                                    ),
                                                  ),
                                                  onPressed: _isSavingNextWird
                                                      ? null
                                                      : () async {
                                                          if (_isSavingNextWird) {
                                                            return;
                                                          }
                                                          setState(
                                                            () =>
                                                                _isSavingNextWird =
                                                                    true,
                                                          );
                                                          try {
                                                            await WirdCompletionService.complete(
                                                              context: context,
                                                              isKahfMode: state
                                                                  .isKahfMode,
                                                              isWirdMode: state
                                                                  .isWirdMode,
                                                              khatmaId: state
                                                                  .khatmaId,
                                                              wirdIndex: state
                                                                  .wirdIndex,
                                                            );
                                                            if (!context
                                                                .mounted) {
                                                              return;
                                                            }
                                                            context
                                                                .read<
                                                                  QuranCubit
                                                                >()
                                                                .jumpToWird(
                                                                  startPage:
                                                                      nextWird
                                                                          .startPage,
                                                                  endPage: nextWird
                                                                      .endPage,
                                                                  index: nextWird
                                                                      .wirdIndex,
                                                                );
                                                            _showTopNotification(
                                                              context,
                                                              'تقبل الله طاعتكم! تم الانتقال للورد التالي',
                                                            );
                                                          } finally {
                                                            if (mounted) {
                                                              setState(
                                                                () =>
                                                                    _isSavingNextWird =
                                                                        false,
                                                              );
                                                            }
                                                          }
                                                        },
                                                  child: _isSavingNextWird
                                                      ? Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .center,
                                                          children: [
                                                            SizedBox(
                                                              width: 16,
                                                              height: 16,
                                                              child:
                                                                  CircularProgressIndicator(
                                                                    strokeWidth:
                                                                        2,
                                                                    color:
                                                                        onBar,
                                                                  ),
                                                            ),
                                                            const SizedBox(
                                                              width: 8,
                                                            ),
                                                            const Text(
                                                              'جارٍ الحفظ...',
                                                              style: TextStyle(
                                                                fontFamily:
                                                                    AppConsts
                                                                        .cairo,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                            ),
                                                          ],
                                                        )
                                                      : const Text(
                                                          'الورد التالي',
                                                          style: TextStyle(
                                                            fontFamily:
                                                                AppConsts.cairo,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        ),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (state.isAutoScrolling && _showAutoScrollMenu)
                      Positioned(
                        bottom: 24,
                        left: 0,
                        right: 0,
                        child: AutoScrollControlOverlay(
                          paperColor: savedColor,
                          currentPage: _currentIndex - (start - 1) + 1,
                          totalPages: _itemCount,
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
                          onCompletion: () async {
                            await WirdCompletionService.complete(
                              context: context,
                              isKahfMode: state.isKahfMode,
                              isWirdMode: state.isWirdMode,
                              khatmaId: state.khatmaId,
                              wirdIndex: state.wirdIndex,
                            );
                            if (context.mounted) {
                              _showTopNotification(
                                context,
                                'تقبل الله طاعتكم! تم إتمام القراءة بنجاح',
                              );
                            }
                          },
                          onStop: () =>
                              context.read<QuranCubit>().stopAutoScroll(),
                        ),
                      ),
                    // Single Tap Menu (PageActionBar)
                    if (_showMenu && !hasAudioSession)
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: _toggleMenu,
                          behavior: HitTestBehavior.translucent,
                          child: Container(color: Colors.transparent),
                        ),
                      ),
                    if (_showMenu && !hasAudioSession)
                      SafeArea(
                        child: PageActionBar(
                          pageNumber: _currentIndex + 1,
                          onDismiss: _toggleMenu,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static void _showTopNotification(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    GoldToast.show(
      context,
      message.replaceAll('✅ ', '').replaceAll('❌ ', ''),
      variant: isError ? GoldPopupVariant.error : GoldPopupVariant.success,
    );
  }
}
