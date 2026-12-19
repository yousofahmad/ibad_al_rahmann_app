import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/optional_mushaf_playback_navigation.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/theme/quran_theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/search/search_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:ibad_al_rahmann/services/daily_tracker_service.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_pagination.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'widgets/core/quran_screen_body.dart';

import '../../../widgets/app_skeleton.dart';

class QuranScreen extends StatefulWidget {
  /// ZERO-based page index to open on (PageController convention,
  /// same as the saved last_quran_page) — NOT the 1-based page
  /// number. Callers with a page number must subtract 1.
  final int? initialPage;
  final bool isWirdMode;
  final bool isKahfMode;
  final String? khatmaId;
  final int? targetStartPage;
  final int? targetEndPage;
  final int? wirdIndex;

  const QuranScreen({
    super.key,
    this.initialPage,
    this.isWirdMode = false,
    this.isKahfMode = false,
    this.khatmaId,
    this.targetStartPage,
    this.targetEndPage,
    this.wirdIndex,
  });

  @override
  State<QuranScreen> createState() => _QuranScreenState();
}

class _QuranScreenState extends State<QuranScreen> {
  int? _cachedPage;
  bool _isInitialized = false;
  late QuranCubit _quranCubit;
  late VersePlayerCubit _versePlayerCubit;
  late QuranThemeCubit _quranThemeCubit;
  late SearchCubit _searchCubit;

  @override
  void initState() {
    super.initState();
    // Default to edgeToEdge (shows status bar).
    // It will be toggled to immersiveSticky only when in "Full Screen" Mushaf mode.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WakelockPlus.enable();
    _initializeCache();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
  }

  Future<void> _initializeCache() async {
    try {
      // Load separate page progress for Mushaf vs Wird vs Kahf
      if (widget.initialPage != null) {
        _cachedPage = widget.initialPage;
      } else if (widget.isKahfMode) {
        _cachedPage = await DailyTrackerService.getKahfProgress();
      } else if (widget.isWirdMode) {
        _cachedPage = CacheHelper.prefs.getInt('last_wird_page');
      } else {
        _cachedPage = CacheHelper.prefs.getInt('last_quran_page');
      }

      _quranCubit = QuranCubit(
        QuranRepo(tablet: true, initialPage: _cachedPage),
        isWirdMode: widget.isWirdMode,
        isKahfMode: widget.isKahfMode,
        khatmaId: widget.khatmaId,
        wirdStartPage: widget.targetStartPage,
        targetEndPage: widget.targetEndPage,
        wirdIndex: widget.wirdIndex,
        // Explicit target (zero-based) must also win inside the cubit,
        // whose async last-page load otherwise overwrites currentPage
        // with the saved last-read page (jump-to-mistake bug).
        initialPageIndex: widget.initialPage,
      );
      _versePlayerCubit = VersePlayerCubit();
      _quranThemeCubit = QuranThemeCubit();
      _searchCubit = SearchCubit();

      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
      }
    } catch (e) {
      debugPrint("Error initializing Quran Screen: $e");
      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
      }
    }
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    WakelockPlus.disable();
    _searchCubit.close();
    _quranCubit.close();
    _versePlayerCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: AppSkeleton.quranPage(),
      );
    }
    return MultiBlocProvider(
      providers: [
        BlocProvider<QuranCubit>.value(value: _quranCubit),
        BlocProvider<VersePlayerCubit>.value(value: _versePlayerCubit),
        BlocProvider<SearchCubit>.value(value: _searchCubit),
        BlocProvider<QuranThemeCubit>.value(value: _quranThemeCubit),
        BlocProvider<ThemeCubit>.value(value: _quranThemeCubit),
      ],
      child: BlocListener<VersePlayerCubit, VersePlayerState>(
        listenWhen: (prev, curr) =>
            prev.currentVerse?.surahNumber != curr.currentVerse?.surahNumber ||
            prev.currentVerse?.verseNumber != curr.currentVerse?.verseNumber ||
            (!MushafPagination.isBuiltin &&
                prev.activeWordIndex != curr.activeWordIndex),
        listener: (context, playerState) {
          final verse = playerState.currentVerse;
          if (verse != null) {
            final quranCubit = context.read<QuranCubit>();
            final int? targetPageIndex;
            if (MushafPagination.isBuiltin) {
              // Keep the original 1405 behavior exactly verse-based.
              targetPageIndex =
                  MushafPagination.pageForAyah(
                    verse.surahNumber,
                    verse.verseNumber,
                  ) -
                  1;
            } else {
              // Optional layouts may split an ayah across pages. Audio timing
              // uses the same one-based QuranWord.position as the sidecar.
              targetPageIndex =
                  OptionalMushafPlaybackNavigation.targetPageIndex(
                    surah: verse.surahNumber,
                    ayah: verse.verseNumber,
                    currentPageIndex: quranCubit.state.currentPage,
                    oneBasedWordPosition: playerState.activeWordIndex,
                    followWords: _versePlayerCubit.isHighlightWordByWord,
                  );
            }
            if (targetPageIndex != null &&
                quranCubit.state.currentPage != targetPageIndex) {
              final revision = MushafPagination.revision;
              quranCubit.jumpToPage(targetPageIndex);
              if (revision == MushafPagination.revision) {
                // jumpToPage moves the repository controller but does not emit;
                // emit the zero-based index so every local PageController follows.
                quranCubit.onQuranPageChanged(targetPageIndex);
              }
            }
          }
        },
        child: BlocBuilder<ThemeCubit, ThemeState>(
          builder: (context, themeState) {
            return BlocBuilder<QuranCubit, QuranState>(
              builder: (context, quranState) {
                ThemeData themeData = themeState.mode == ThemeMode.dark
                    ? themeState.theme.dark
                    : themeState.theme.light;

                final paperColor = quranState.isKahfMode
                    ? quranState.kahfPaperColor
                    : (quranState.isWirdMode
                          ? quranState.wirdPaperColor
                          : quranState.quranPaperColor);

                final isFullLayout =
                    quranState.layout == QuranLayout.full ||
                    quranState.isWirdMode ||
                    quranState.isKahfMode;

                // The Mushaf background has two states:
                // 1. Full Layout: Entire screen is the paper color (Special Treatment).
                // 2. Minimized Layout: Background follows the app's primary theme color.
                final effectiveBg = isFullLayout
                    ? (paperColor ?? themeData.scaffoldBackgroundColor)
                    : themeData.primaryColor;

                final isLight = effectiveBg.computeLuminance() > 0.5;

                themeData = themeData.copyWith(
                  brightness: isLight ? Brightness.light : Brightness.dark,
                  scaffoldBackgroundColor: effectiveBg,
                  // Removed forced primaryColor/canvasColor overrides to respect the original theme colors
                  iconTheme: IconThemeData(
                    color: isLight ? Colors.black54 : Colors.white70,
                  ),
                );

                final bgColor = effectiveBg;

                return Theme(
                  data: themeData,
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: SystemUiOverlayStyle(
                      statusBarColor: Colors.transparent,
                      statusBarIconBrightness: isLight
                          ? Brightness.dark
                          : Brightness.light,
                      systemNavigationBarColor: Colors.transparent,
                    ),
                    child: Container(
                      color: bgColor,
                      child: Scaffold(
                        backgroundColor: bgColor,
                        extendBody: true, // FIX: Extends body behind bottom nav
                        extendBodyBehindAppBar:
                            true, // FIX: Extends body behind app bar
                        resizeToAvoidBottomInset: false,
                        body: const QuranScreenBody(),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
