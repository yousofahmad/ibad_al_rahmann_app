import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/easy_page_scroll_physics.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/core/services/intro_service.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/wird/bloc/khatma_cubit.dart';
import 'package:ibad_al_rahmann/features/wird/services/wird_completion_service.dart';

import '../../../../../core/app_constants.dart';
import '../menus/single_tap_menu.dart';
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
  late ScrollController _autoScrollController;
  int _currentIndex = 0;
  int _itemCount = 0;
  bool _showOverlays = true;
  bool _showMenu = false;
  Timer? _hideMenuTimer;
  double _cachedPageHeight = 800;
  late Ticker _ticker;
  double _lastElapsedMillis = 0;
  bool _wasAutoScrolling = false;
  // Proposal #21 (UX side of P1-10): disables the "الورد التالي" button
  // with a spinner while the completion write lands.
  bool _isSavingNextWird = false;
  late AnimationController _autoScrollMenuController;

  @override
  void initState() {
    super.initState();
    _currentIndex = (widget.targetStartPage ?? 1) - 1;
    _controller = PageController(initialPage: 0);
    _autoScrollController = ScrollController();
    _ticker = createTicker(_onTick);

    _autoScrollMenuController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    // Resume an auto-scroll that was already on when this widget was built
    // (mirrors FullQuranWidget).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = context.read<QuranCubit>().state;
      if (state.isAutoScrolling && !_ticker.isTicking) {
        _wasAutoScrolling = true;
        if (_cachedPageHeight == 0) {
          _cachedPageHeight = MediaQuery.of(context).size.height * 0.9;
        }
        final relative = _relativeIndex(state);
        if (_autoScrollController.hasClients) {
          _autoScrollController.jumpTo(relative * _cachedPageHeight);
        } else {
          _autoScrollController.dispose();
          _autoScrollController = ScrollController(
            initialScrollOffset: relative * _cachedPageHeight,
          );
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              !_ticker.isTicking &&
              !context.read<QuranCubit>().state.isAutoScrollPaused) {
            _startAutoScroll();
          }
        });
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

  /// Ticker callback: drives auto-scroll from the elapsed delta (Rule 16),
  /// so speed is frame-rate independent. Mirrors FullQuranWidget._onTick.
  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final state = context.read<QuranCubit>().state;
    if (state.isAutoScrolling &&
        !state.isAutoScrollPaused &&
        _autoScrollController.hasClients) {
      final double currentMillis = elapsed.inMicroseconds / 1000.0;
      double deltaMillis = currentMillis - _lastElapsedMillis;
      if (_lastElapsedMillis == 0 || deltaMillis > 100) deltaMillis = 16.6;
      _lastElapsedMillis = currentMillis;

      final double pixelsPerMs = 0.05 * state.autoScrollSpeed;
      final double move = deltaMillis * pixelsPerMs;

      final double currentOffset = _autoScrollController.offset;
      final maxExtent = _autoScrollController.position.maxScrollExtent;

      if (currentOffset < maxExtent) {
        _autoScrollController.jumpTo(currentOffset + move);

        if (_cachedPageHeight > 0 && _itemCount > 0) {
          final int relative =
              (_autoScrollController.offset / _cachedPageHeight).round().clamp(
                0,
                _itemCount - 1,
              );
          final int absolute =
              relative +
              ((state.wirdStartPage ?? widget.targetStartPage ?? 1) - 1);
          if (absolute != _currentIndex) {
            _currentIndex = absolute;
            context.read<QuranCubit>().onQuranPageChanged(_currentIndex);
          }
        }
      } else {
        context.read<QuranCubit>().stopAutoScroll();
      }
    } else {
      _lastElapsedMillis = elapsed.inMicroseconds / 1000.0;
    }
  }

  void _startAutoScroll() {
    _lastElapsedMillis = 0;
    _ticker.start();
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _controller.dispose();
    _autoScrollController.dispose();
    _ticker.dispose();
    _autoScrollMenuController.dispose();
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
    _cachedPageHeight = MediaQuery.of(context).size.height * 0.9;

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
            if (state.isAutoScrolling != _wasAutoScrolling) {
              _wasAutoScrolling = state.isAutoScrolling;
              if (state.isAutoScrolling) {
                if (_cachedPageHeight == 0) {
                  _cachedPageHeight =
                      MediaQuery.of(context).size.height * 0.9;
                }
                final relative = _relativeIndex(state);
                if (!_ticker.isTicking) {
                  if (_autoScrollController.hasClients) {
                    _autoScrollController.jumpTo(
                      relative * _cachedPageHeight,
                    );
                  } else {
                    _autoScrollController.dispose();
                    _autoScrollController = ScrollController(
                      initialScrollOffset: relative * _cachedPageHeight,
                    );
                  }
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_ticker.isTicking) _startAutoScroll();
                  });
                }
              } else {
                _ticker.stop();
                final relative = _relativeIndex(state);
                if (_controller.hasClients) {
                  _controller.jumpToPage(relative);
                } else {
                  _controller.dispose();
                  _controller = PageController(initialPage: relative);
                }
              }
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
              } else if (state.isAutoScrolling &&
                  _autoScrollController.hasClients) {
                _autoScrollController.jumpTo(
                  (relative * _cachedPageHeight).clamp(
                    0.0,
                    _autoScrollController.position.maxScrollExtent,
                  ),
                );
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
            body: SafeArea(
              bottom: false,
              top: false,
              left: isLandscape,
              right: isLandscape,
              child: GestureDetector(
                onTap: _toggleMenu,
                onDoubleTap: () {
                  if (state.isAutoScrolling) {
                    context.read<QuranCubit>().setAutoScrollPaused(true);
                    _autoScrollMenuController.forward();
                  } else {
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
                              : ListView.builder(
                                  controller: _autoScrollController,
                                  scrollDirection: Axis.vertical,
                                  cacheExtent:
                                      MediaQuery.of(context).size.height * 3.0,
                                  physics: const ClampingScrollPhysics(),
                                  itemCount: _itemCount,
                                  // Rule 16: O(1) layout; must match the
                                  // SizedBox height of each item below.
                                  itemExtent: _cachedPageHeight,
                                  itemBuilder: (context, index) {
                                    final realPageIndex = index + (start - 1);
                                    return SizedBox(
                                      height: _cachedPageHeight,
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
                                        startAyah: state.isKahfMode ? 1 : null,
                                        endSuraNumber: state.isKahfMode
                                            ? 18
                                            : null,
                                        endAyah: state.isKahfMode ? 110 : null,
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
                                  if (state.isWirdMode &&
                                      state.khatmaId != null &&
                                      state.wirdIndex != null)
                                    Padding(
                                      padding: EdgeInsets.only(top: 8.h),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: onBar,
                                                foregroundColor: barBg,
                                                elevation: 0,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                              ),
                                              onPressed: () async {
                                                await WirdCompletionService.complete(
                                                  context: context,
                                                  isKahfMode: state.isKahfMode,
                                                  isWirdMode: state.isWirdMode,
                                                  khatmaId: state.khatmaId,
                                                  wirdIndex: state.wirdIndex,
                                                );
                                                _showTopNotification(
                                                  context,
                                                  'تقبل الله طاعتكم! تم إتمام القراءة بنجاح',
                                                );
                                              },
                                              child: const Text(
                                                'أتممت الورد',
                                                style: TextStyle(
                                                  fontFamily: AppConsts.cairo,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          BlocBuilder<KhatmaCubit, KhatmaState>(
                                            builder: (context, khatmaState) {
                                              final nextWird = context
                                                  .read<KhatmaCubit>()
                                                  .getNextWird(state.khatmaId!);
                                              if (nextWird == null)
                                                return const SizedBox.shrink();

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
                                                              isKahfMode:
                                                                  state
                                                                      .isKahfMode,
                                                              isWirdMode:
                                                                  state
                                                                      .isWirdMode,
                                                              khatmaId:
                                                                  state
                                                                      .khatmaId,
                                                              wirdIndex:
                                                                  state
                                                                      .wirdIndex,
                                                            );
                                                            if (!context.mounted) {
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
                                                                  endPage:
                                                                      nextWird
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
                                                              child: CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                                color: onBar,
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
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Notification',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (ctx, anim1, anim2) {
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 25),
            child: Material(
              color: Colors.transparent,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  // Proposal #22: gold, not hardcoded green (Rule 9/24
                  // theming). Errors stay red.
                  color: isError ? Colors.red : const Color(0xFFD0A871),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: 'cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic)),
          child: FadeTransition(opacity: anim1, child: child),
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 2500), () {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    });
  }
}
