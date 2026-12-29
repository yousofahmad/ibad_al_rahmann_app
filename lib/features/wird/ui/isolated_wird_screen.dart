import 'dart:async';
import 'package:ibad_al_rahmann/core/widgets/system_navigation_inset.dart';
import '../../../core/theme/app_tokens.dart';

import 'package:flutter/material.dart';

import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/core/services/intro_service.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/theme/quran_theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/menus/single_tap_menu.dart';
import 'package:ibad_al_rahmann/features/wird/bloc/khatma_cubit.dart';
import 'package:ibad_al_rahmann/features/wird/data/wird_model.dart';
import 'package:ibad_al_rahmann/features/wird/services/wird_completion_service.dart';
import 'package:ibad_al_rahmann/features/wird/services/wird_opened.dart';
import 'package:ibad_al_rahmann/features/wird/ui/khatma_stats_screen.dart';
import 'package:ibad_al_rahmann/features/wird/ui/delayed_completion_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/selected_mushaf_page_widget.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/auto_scroll_control_overlay.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/auto_scroll_engine.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/mushaf_cutout_safe_area.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';

/// A completely isolated screen for reading the Daily Wird or Surah Al-Kahf.
/// It creates its own QuranCubit with a localized state to avoid interfering
/// with the main Mushaf's current page or layout.
class IsolatedWirdScreen extends StatefulWidget {
  final bool isWirdMode;
  final bool isKahfMode;
  final String? khatmaId;
  final int targetStartPage;
  final int targetEndPage;
  final int? wirdIndex;

  const IsolatedWirdScreen({
    super.key,
    this.isWirdMode = false,
    this.isKahfMode = false,
    this.khatmaId,
    this.targetStartPage = 1,
    this.targetEndPage = 604,
    this.wirdIndex,
  });

  @override
  State<IsolatedWirdScreen> createState() => _IsolatedWirdScreenState();
}

class _IsolatedWirdScreenState extends State<IsolatedWirdScreen>
    with TickerProviderStateMixin {
  late QuranCubit _localQuranCubit;
  late PageController _pageController;
  late final AutoScrollEngine _engine;
  int _currentIndex = 0;
  late int _itemCount;
  bool _showOverlays = true;
  bool _showMenu = false;
  bool _hasInitializedWirdPage = false;
  // Proposal #21: true while the next-Wird completion is saving, so the
  // "الورد التالي" button is disabled with a spinner instead of
  // accepting double taps during the awaited write.
  bool _isSavingNextWird = false;

  // Auto-scroll logic (unified engine)
  bool _wasAutoScrolling = false;
  bool _showAutoScrollMenu = false;
  Timer? _hideMenuTimer;
  double _savedFraction = 0;
  int _savedFractionPage = -1;

  @override
  void initState() {
    super.initState();
    // D3 (Rule 11): mark this Wird opened so the Khatma details button
    // reads "أكمل القراءة" even if the reader stays on the first page.
    // initState is the funnel for every entry point (details button, wird
    // list, home cards, notification deep links). Kahf mode has no khatma,
    // so it never sets the flag.
    if (widget.isWirdMode && widget.khatmaId != null) {
      final idx =
          widget.wirdIndex ?? _currentWirdIndexFromCubit(widget.khatmaId!);
      if (idx != null) {
        unawaited(markWirdOpened(widget.khatmaId!, idx));
      }
    }
    // Enable wakelock to prevent screen from turning off while reading
    WakelockPlus.enable();

    // Hide status bar for immersive reading
    SystemUiModeGate.setMode(SystemUiMode.immersiveSticky);

    _itemCount = widget.targetEndPage - widget.targetStartPage + 1;
    _localQuranCubit = QuranCubit(
      QuranRepo(tablet: true),
      isWirdMode: widget.isWirdMode,
      isKahfMode: widget.isKahfMode,
      khatmaId: widget.khatmaId,
      wirdStartPage: widget.targetStartPage,
      targetEndPage: widget.targetEndPage,
      wirdIndex: widget.wirdIndex,
    );
    _pageController = PageController();
    _engine = AutoScrollEngine(
      vsync: this,
      onPageIndexChanged: (index) {
        _currentIndex = index;
        _localQuranCubit.onQuranPageChanged(widget.targetStartPage + index - 1);
        if (mounted) setState(() {});
      },
      onFinished: () {
        if (!mounted) return;
        _localQuranCubit.setAutoScrollFinished(true);
        setState(() => _showAutoScrollMenu = true);
        _hideMenuTimer?.cancel();
      },
      onManualPause: () {
        if (!mounted) return;
        _localQuranCubit.setAutoScrollPaused(true);
        setState(() => _showAutoScrollMenu = true);
        _hideMenuTimer?.cancel();
      },
      isAudioPlaying: () => context.read<VersePlayerCubit>().isPlaying,
    );

    // If auto-scroll was already on when this screen was built, remember
    // it so the listener below only reacts to real transitions.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_localQuranCubit.state.isAutoScrolling) {
        _wasAutoScrolling = true;
      }
    });
  }

  Future<void> _checkFirstTime(BuildContext context) async {
    final prefs = CacheHelper.prefs;
    final bool seen = prefs.getBool('seen_wird_instructions') ?? false;
    if (!seen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          IntroService.showQuranIntro(context);
        }
        prefs.setBool('seen_wird_instructions', true);
      });
    }
  }

  /// D3 (Rule 11): the Wird-opened flag for the old-format deep link,
  /// where no wirdIndex is passed — resolve the khatma's current Wird
  /// instead. Returns null when the cubit/khatma is unavailable (the flag
  /// stays unset; the button falls back to the saved-page check).
  int? _currentWirdIndexFromCubit(String khatmaId) {
    try {
      return context
          .read<KhatmaCubit>()
          .getKhatmaById(khatmaId)
          ?.currentWirdIndex;
    } catch (_) {
      return null;
    }
  }

  void _showInstructions(BuildContext context) {
    IntroService.showQuranIntro(context);
  }

  @override
  void dispose() {
    // Restore status bar
    WakelockPlus.disable();
    SystemUiModeGate.setMode(SystemUiMode.edgeToEdge);

    _hideMenuTimer?.cancel();
    _engine.dispose();
    _pageController.dispose();
    _localQuranCubit.close();
    super.dispose();
  }

  void _startHideMenuTimer() {
    _hideMenuTimer?.cancel();
    _hideMenuTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_localQuranCubit.state.isAutoScrollPaused) {
        setState(() => _showAutoScrollMenu = false);
      }
    });
  }

  void _onFinishWird() async {
    final khatma = widget.khatmaId != null
        ? context.read<KhatmaCubit>().getKhatmaById(widget.khatmaId!)
        : null;
    final khatmaName = (khatma?.name.isNotEmpty == true)
        ? khatma!.name
        : 'ختمة القرآن الكريم';

    final isFinished = await WirdCompletionService.complete(
      context: context,
      isKahfMode: widget.isKahfMode,
      isWirdMode: widget.isWirdMode,
      khatmaId: widget.khatmaId,
      wirdIndex: widget.wirdIndex,
    );

    if (!mounted) return;
    // Restore UI before navigating to avoid black screen
    SystemUiModeGate.setMode(SystemUiMode.edgeToEdge);

    if (isFinished) {
      await showKhatmaCompletionCelebrationDialog(
        context,
        khatmaName: khatmaName,
      );
    } else {
      await GoldPopup.show(
        context,
        title: 'تقبل الله طاعتكم',
        message: 'أتممت القراءة بنجاح، تقبل الله منا ومنكم صالح الأعمال.',
        variant: GoldPopupVariant.celebration,
        icon: Icons.check_circle_rounded,
      );
    }

    if (!mounted) return;
    // If launched from a notification the stack may only have this screen.
    // popUntil(isFirst) goes to home safely; if there are multiple routes, pop() works normally.
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      nav.popUntil((route) => route.isFirst);
    }
  }

  /// Proposal #21 (UX side of P1-10): the "الورد التالي" handler. The
  /// completion write is awaited BEFORE navigating (P1-10), and while it
  /// is saving the button is disabled with a spinner
  /// ([_isSavingNextWird]) so a double tap cannot fire the write twice.
  Future<void> _goToNextWird(BuildContext context, WirdModel nextWird) async {
    if (_isSavingNextWird) return;
    setState(() => _isSavingNextWird = true);
    try {
      // P1-10 (Rule 22): await the completion write BEFORE navigating, so
      // the next Wird screen never reads a stale currentWirdIndex — and
      // honour a khatma-finishing completion exactly like _onFinishWird
      // instead of navigating to a next Wird that no longer exists.
      final isFinished = await WirdCompletionService.complete(
        context: context,
        isKahfMode: widget.isKahfMode,
        isWirdMode: widget.isWirdMode,
        khatmaId: widget.khatmaId,
        wirdIndex: widget.wirdIndex,
      );
      if (!context.mounted) {
        return;
      }
      if (isFinished) {
        final khatma = widget.khatmaId != null
            ? context.read<KhatmaCubit>().getKhatmaById(widget.khatmaId!)
            : null;
        final khatmaName = (khatma?.name.isNotEmpty == true)
            ? khatma!.name
            : 'ختمة القرآن الكريم';
        // Restore UI before leaving the immersive reader, as _onFinishWird does.
        SystemUiModeGate.setMode(SystemUiMode.edgeToEdge);
        await showKhatmaCompletionCelebrationDialog(
          context,
          khatmaName: khatmaName,
        );
        if (!context.mounted) {
          return;
        }
        Navigator.of(context).pop();
        return;
      }
      GoldToast.show(
        context,
        "تم إتمام الورد بنجاح! جاري الانتقال للورد التالي...",
      );
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => IsolatedWirdScreen(
            isWirdMode: true,
            khatmaId: widget.khatmaId,
            wirdIndex: nextWird.wirdIndex,
            targetStartPage: nextWird.startPage,
            targetEndPage: nextWird.endPage,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSavingNextWird = false);
      }
    }
  }

  void _toggleOverlays() {
    setState(() {
      _showOverlays = !_showOverlays;
      if (_showOverlays) {
        SystemUiModeGate.setMode(SystemUiMode.edgeToEdge);
      } else {
        SystemUiModeGate.setMode(SystemUiMode.immersiveSticky);
      }
    });
  }

  void _toggleMenu(BuildContext context) {
    final playerCubit = context.read<VersePlayerCubit>();
    if (playerCubit.hasAudioSession) {
      setState(() => _showMenu = false);
      playerCubit.toggleUiOnly();
      return;
    }
    setState(() {
      _showMenu = !_showMenu;
    });
  }

  /// One mushaf page (shared by the PageView and the auto-scroll list).
  Widget _buildPageWidget(int index, Color bgColor, bool isActuallyDark) {
    return BlocBuilder<KhatmaCubit, KhatmaState>(
      builder: (context, state) {
        int? sSura, sAyah, eSura, eAyah;

        if (widget.isKahfMode) {
          sSura = 18;
          sAyah = 1;
          eSura = 18;
          eAyah = 110;
        } else if (widget.isWirdMode &&
            widget.khatmaId != null &&
            state is KhatmaLoaded) {
          final khatma = state.khatmas.firstWhere(
            (k) => k.id == widget.khatmaId,
            orElse: () => state.khatmas.first,
          );
          if (widget.wirdIndex != null &&
              widget.wirdIndex! < khatma.wirds.length) {
            final wird = khatma.wirds[widget.wirdIndex!];
            sSura = wird.startSuraNumber;
            sAyah = wird.startAyah;
            eSura = wird.endSuraNumber;
            eAyah = wird.endAyah;
          }
        }

        final isLandscape =
            MediaQuery.of(context).orientation == Orientation.landscape;
        return SelectedMushafPageWidget(
          pageNumber: widget.targetStartPage + index,
          showHeader: true,
          showPageNumber: true,
          paperColorOverride: bgColor,
          textColorOverride: isActuallyDark ? AppTokens.white : AppTokens.black,
          startSuraNumber: sSura,
          startAyah: sAyah,
          endSuraNumber: eSura,
          endAyah: eAyah,
          isLandscape: isLandscape,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<QuranCubit>.value(value: _localQuranCubit),
        BlocProvider<VersePlayerCubit>(create: (_) => VersePlayerCubit()),
        BlocProvider<QuranThemeCubit>(create: (_) => QuranThemeCubit()),
        BlocProvider<ThemeCubit>(create: (c) => c.read<QuranThemeCubit>()),
      ],
      child: BlocListener<QuranCubit, QuranState>(
        listener: (context, state) {
          _engine.secondsPerPage = state.autoScrollSecondsPerPage;
          if (!_hasInitializedWirdPage && state.currentPage != null) {
            _hasInitializedWirdPage = true;
            final int relative =
                (state.currentPage! - (widget.targetStartPage - 1)).clamp(
                  0,
                  _itemCount - 1,
                );
            _currentIndex = relative;
            if (state.isAutoScrolling) {
              _wasAutoScrolling = true;
              _engine.startAt(relative);
              if (state.isAutoScrollPaused) _engine.setPaused(true);
            } else if (_pageController.hasClients) {
              _pageController.jumpToPage(relative);
            }
          }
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
                if (mounted && _pageController.hasClients) {
                  _pageController.jumpToPage(_currentIndex);
                }
              });
            }
          } else if (state.isAutoScrolling) {
            _engine.setPaused(state.isAutoScrollPaused);
          }
          if (state.layout == QuranLayout.full && _showOverlays) {
            _toggleOverlays();
          } else if (state.layout == QuranLayout.min && !_showOverlays) {
            _toggleOverlays();
          }
        },
        child: Builder(
          builder: (context) {
            final hasAudioSession = context.select(
              (VersePlayerCubit cubit) => cubit.hasAudioSession,
            );
            final quranState = context.watch<QuranCubit>().state;
            final paperColorState = quranState.isKahfMode
                ? quranState.kahfPaperColor
                : quranState.wirdPaperColor;
            final bgColor = paperColorState ?? AppTokens.white;
            final isActuallyDark = bgColor.computeLuminance() < 0.4;
            final appThemeState = context.watch<QuranThemeCubit>().state;
            final themeData = isActuallyDark
                ? appThemeState.theme.dark
                : appThemeState.theme.light;

            final isAutoScrolling = quranState.isAutoScrolling;

            return Theme(
              data: themeData,
              child: Builder(
                builder: (context) {
                  // Get the bar color directly from the BLoC for absolute consistency with the Mushaf
                  final quranTheme = context
                      .watch<QuranThemeCubit>()
                      .state
                      .theme;
                  final Color barColor = quranTheme.light.primaryColor;

                  // Determine onBar color based on barColor brightness, same as PageActionBar
                  final Color onBar =
                      ThemeData.estimateBrightnessForColor(barColor) ==
                          Brightness.dark
                      ? AppTokens.white
                      : AppTokens.black87;

                  String khatmaName = widget.isKahfMode
                      ? "سورة الكهف"
                      : "مصحف الورد";
                  final khatmaState = context.read<KhatmaCubit>().state;
                  if (khatmaState is KhatmaLoaded && !widget.isKahfMode) {
                    final khatma = khatmaState.khatmas
                        .where((k) => k.id == widget.khatmaId)
                        .firstOrNull;
                    if (khatma != null) khatmaName = khatma.name;
                  }

                  // Show instructions for first-time users using correct theme context
                  _checkFirstTime(context);

                  return AnnotatedRegion<SystemUiOverlayStyle>(
                    value: SystemUiOverlayStyle(
                      statusBarIconBrightness: isActuallyDark
                          ? Brightness.light
                          : Brightness.dark,
                    ),
                    child: Scaffold(
                      backgroundColor: bgColor,
                      body: MushafCutoutSafeArea(
                        child: Stack(
                          children: [
                            // ── Mushaf Content ──
                            // Mini layout (bars shown): the page shrinks
                            // between the top/bottom bars instead of
                            // running underneath them (Yousef 2026-12-20).
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeInOut,
                              top: (_showOverlays && !isAutoScrolling)
                                  ? MediaQuery.of(context).padding.top + 60.h
                                  : 0,
                              bottom: (_showOverlays && !isAutoScrolling)
                                  ? 120.h
                                  : 0,
                              left: 0,
                              right: 0,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (isAutoScrolling) {
                                    _localQuranCubit.setAutoScrollPaused(true);
                                    setState(() => _showAutoScrollMenu = true);
                                    _hideMenuTimer?.cancel();
                                  } else {
                                    _toggleMenu(context);
                                  }
                                },
                                onDoubleTap: () {
                                  if (!isAutoScrolling) {
                                    _localQuranCubit.changeLayout();
                                  }
                                },
                                child: isAutoScrolling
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
                                            itemCount: _itemCount,
                                          );
                                          return _engine.wrap(
                                            ListView.builder(
                                              controller: _engine.controller,
                                              scrollDirection: Axis.vertical,
                                              cacheExtent:
                                                  constraints.maxHeight * 2,
                                              physics:
                                                  const ClampingScrollPhysics(),
                                              itemCount: _itemCount,
                                              itemExtent: extent,
                                              itemBuilder: (context, index) {
                                                return SizedBox(
                                                  height: extent,
                                                  child: _buildPageWidget(
                                                    index,
                                                    bgColor,
                                                    isActuallyDark,
                                                  ),
                                                );
                                              },
                                            ),
                                          );
                                        },
                                      )
                                    : PageView.builder(
                                        allowImplicitScrolling: true,
                                        controller: _pageController,
                                        itemCount: _itemCount,
                                        reverse: false,
                                        onPageChanged: (idx) {
                                          setState(() => _currentIndex = idx);
                                          _localQuranCubit.onQuranPageChanged(
                                            widget.targetStartPage + idx - 1,
                                          );
                                        },
                                        itemBuilder: (context, index) =>
                                            _buildPageWidget(
                                              index,
                                              bgColor,
                                              isActuallyDark,
                                            ),
                                      ),
                              ),
                            ),

                            // ── Top Bar Overlay ──
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                                height: (_showOverlays && !isAutoScrolling)
                                    ? MediaQuery.of(context).padding.top + 60.h
                                    : 0,
                                child: AnimatedOpacity(
                                  duration: const Duration(milliseconds: 200),
                                  opacity: (_showOverlays && !isAutoScrolling)
                                      ? 1.0
                                      : 0.0,
                                  child: SingleChildScrollView(
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    child: Container(
                                      padding: EdgeInsets.only(
                                        top: MediaQuery.of(context).padding.top,
                                        left: 12,
                                        right: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: barColor,
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppTokens.black.withAlpha(
                                              40,
                                            ),
                                            blurRadius: 10,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: SizedBox(
                                        height: 60.h,
                                        child: Row(
                                          children: [
                                            IconButton(
                                              icon: Icon(
                                                Icons.arrow_back_ios_rounded,
                                                color: onBar,
                                              ),
                                              onPressed: () =>
                                                  Navigator.pop(context),
                                            ),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Text(
                                                    khatmaName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontFamily:
                                                          AppConsts.expoArabic,
                                                      fontSize: 14.sp,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: onBar,
                                                    ),
                                                  ),
                                                  Text(
                                                    "من صـ ${widget.targetStartPage.toArabicNums} إلى ${widget.targetEndPage.toArabicNums}",
                                                    style: TextStyle(
                                                      fontFamily:
                                                          AppConsts.cairo,
                                                      fontSize: 10.sp,
                                                      color: onBar.withAlpha(
                                                        180,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                Icons.info_outline_rounded,
                                                color: onBar,
                                              ),
                                              onPressed: () =>
                                                  _showInstructions(context),
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                Icons.palette_outlined,
                                                color: onBar,
                                              ),
                                              onPressed: () =>
                                                  PageActionBar.showColorPalette(
                                                    context,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // ── Bottom Bar Overlay ──
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                                height: (_showOverlays && !isAutoScrolling)
                                    ? 120.h
                                    : 0,
                                child: AnimatedOpacity(
                                  duration: const Duration(milliseconds: 200),
                                  opacity: (_showOverlays && !isAutoScrolling)
                                      ? 1.0
                                      : 0.0,
                                  child: SingleChildScrollView(
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    child: Container(
                                      padding: EdgeInsets.fromLTRB(
                                        16.w,
                                        12.h,
                                        16.w,
                                        16.h,
                                      ),
                                      decoration: BoxDecoration(
                                        color: barColor,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(24),
                                            ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppTokens.black.withAlpha(
                                              40,
                                            ),
                                            blurRadius: 15,
                                            offset: const Offset(0, -4),
                                          ),
                                        ],
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                  child: LinearProgressIndicator(
                                                    value: _itemCount > 1
                                                        ? (_currentIndex /
                                                              (_itemCount - 1))
                                                        : 1.0,
                                                    backgroundColor: onBar
                                                        .withAlpha(20),
                                                    valueColor:
                                                        const AlwaysStoppedAnimation(
                                                          QuranColors
                                                              .mushafGoldOnDark,
                                                        ),
                                                    minHeight: 6,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                "${(_currentIndex + 1).toArabicNums} / ${_itemCount.toArabicNums}",
                                                style: TextStyle(
                                                  color: onBar,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Padding(
                                            padding: EdgeInsets.only(top: 8.h),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child:
                                                      DelayedCompletionButton(
                                                        onPressed:
                                                            _onFinishWird,
                                                      ),
                                                ),
                                                // Next Wird Button (if available)
                                                if (widget.isWirdMode &&
                                                    widget.khatmaId != null)
                                                  BlocBuilder<
                                                    KhatmaCubit,
                                                    KhatmaState
                                                  >(
                                                    builder: (context, khatmaState) {
                                                      final nextWird = context
                                                          .read<KhatmaCubit>()
                                                          .getNextWird(
                                                            widget.khatmaId!,
                                                          );
                                                      if (nextWird == null) {
                                                        return const SizedBox.shrink();
                                                      }

                                                      return Expanded(
                                                        child: Padding(
                                                          padding:
                                                              EdgeInsets.only(
                                                                right: 12.w,
                                                              ),
                                                          child: ElevatedButton(
                                                            style: ElevatedButton.styleFrom(
                                                              backgroundColor:
                                                                  onBar,
                                                              foregroundColor:
                                                                  barColor,
                                                              elevation: 5,
                                                              shadowColor: Colors
                                                                  .black
                                                                  .withValues(
                                                                    alpha: 0.3,
                                                                  ),
                                                              shape: RoundedRectangleBorder(
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      12,
                                                                    ),
                                                              ),
                                                              padding:
                                                                  EdgeInsets.symmetric(
                                                                    vertical:
                                                                        10.h,
                                                                  ),
                                                            ),
                                                            // Proposal #21: the save runs in
                                                            // _goToNextWird, which disables this
                                                            // button with a spinner while the
                                                            // P1-10 awaited completion write lands.
                                                            onPressed:
                                                                _isSavingNextWird
                                                                ? null
                                                                : () {
                                                                    unawaited(
                                                                      _goToNextWird(
                                                                        context,
                                                                        nextWird,
                                                                      ),
                                                                    );
                                                                  },
                                                            child:
                                                                _isSavingNextWird
                                                                ? Row(
                                                                    mainAxisSize:
                                                                        MainAxisSize
                                                                            .min,
                                                                    mainAxisAlignment:
                                                                        MainAxisAlignment
                                                                            .center,
                                                                    children: [
                                                                      SizedBox(
                                                                        width:
                                                                            16,
                                                                        height:
                                                                            16,
                                                                        child: CircularProgressIndicator(
                                                                          strokeWidth:
                                                                              2,
                                                                          color:
                                                                              barColor,
                                                                        ),
                                                                      ),
                                                                      const SizedBox(
                                                                        width:
                                                                            8,
                                                                      ),
                                                                      const Text(
                                                                        "جارٍ الحفظ...",
                                                                        style: TextStyle(
                                                                          fontFamily:
                                                                              AppConsts.cairo,
                                                                          fontWeight:
                                                                              FontWeight.bold,
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  )
                                                                : const Text(
                                                                    "الورد التالي",
                                                                    style: TextStyle(
                                                                      fontFamily:
                                                                          AppConsts
                                                                              .cairo,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .bold,
                                                                    ),
                                                                  ),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                if (!widget.isWirdMode &&
                                                    _currentIndex <
                                                        _itemCount - 1)
                                                  IconButton(
                                                    onPressed: () {
                                                      _pageController.nextPage(
                                                        duration:
                                                            const Duration(
                                                              milliseconds: 400,
                                                            ),
                                                        curve: Curves.easeInOut,
                                                      );
                                                    },
                                                    icon: Icon(
                                                      Icons
                                                          .arrow_forward_ios_rounded,
                                                      color: onBar,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            if (isAutoScrolling && _showAutoScrollMenu)
                              Positioned(
                                bottom: 24,
                                left: 0,
                                right: 0,
                                child: AutoScrollControlOverlay(
                                  paperColor: bgColor,
                                  currentPage: _currentIndex + 1,
                                  totalPages: _itemCount,
                                  progress: _engine.progress,
                                  onInteraction: () {
                                    _hideMenuTimer?.cancel();
                                    if (!_localQuranCubit
                                        .state
                                        .isAutoScrollPaused) {
                                      _startHideMenuTimer();
                                    }
                                  },
                                  onPlay: () {
                                    _localQuranCubit.setAutoScrollPaused(false);
                                    _startHideMenuTimer();
                                  },
                                  onPause: () {
                                    _localQuranCubit.setAutoScrollPaused(true);
                                    _hideMenuTimer?.cancel();
                                  },
                                  onRestart: () {
                                    _localQuranCubit.setAutoScrollFinished(
                                      false,
                                    );
                                    _localQuranCubit.setAutoScrollPaused(false);
                                    _engine.restart();
                                    _startHideMenuTimer();
                                  },
                                  onCompletion: _onFinishWird,
                                  onStop: () =>
                                      _localQuranCubit.stopAutoScroll(),
                                ),
                              ),
                            // Single Tap Menu (PageActionBar)
                            if (_showMenu && !hasAudioSession)
                              Positioned.fill(
                                child: GestureDetector(
                                  onTap: () => _toggleMenu(context),
                                  behavior: HitTestBehavior.translucent,
                                  child: Container(
                                    color: AppTokens.transparent,
                                  ),
                                ),
                              ),
                            if (_showMenu && !hasAudioSession)
                              SafeArea(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: PageActionBar(
                                    pageNumber:
                                        (widget.targetStartPage +
                                        _currentIndex),
                                    onDismiss: () => _toggleMenu(context),
                                  ),
                                ),
                              ),

                            // ── Mini Progress Bar (when overlays are hidden) ──
                            if (!_showOverlays && !isAutoScrolling)
                              Positioned(
                                bottom: 0,
                                left: 0,
                                right: 0,
                                child: LinearProgressIndicator(
                                  value: _itemCount > 1
                                      ? (_currentIndex / (_itemCount - 1))
                                      : 1.0,
                                  backgroundColor: AppTokens.transparent,
                                  valueColor: AlwaysStoppedAnimation(
                                    QuranColors.mushafGold(bgColor),
                                  ),
                                  minHeight: 4,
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
          },
        ),
      ),
    );
  }
}
