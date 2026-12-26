import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:quran/quran.dart';
import '../../../data/quran_word.dart';
import '../../../data/models/page_line.dart';
import '../../../data/db_helper.dart';
import '../../../bloc/quran/quran_cubit.dart';
import '../../../bloc/verse_player/verse_player_cubit.dart';
import '../../../../../core/app_constants.dart';
import '../../../../../core/helpers/extensions/int_extensions.dart';
import '../../../../../core/theme/theme_manager/theme_cubit.dart';
import '../menus/verse_overlay_widget.dart';
import '../../../../../services/mushaf_mistake_service.dart';
import '../../../../../models/mistake_model.dart';
import 'mushaf_word_text.dart';
import '../components/header_widget.dart';
import '../../optional_mushaf_hizb_data.dart';
import '../components/basmallah.dart';
import '../../../../../core/helpers/extensions/screen_details.dart';
import '../../../../../core/theme/quran_theme_extension.dart';
import '../../../../../core/helpers/fonts_helper.dart';
import '../../../../../core/helpers/mushaf_format_repository.dart';
import '../../../../../core/helpers/mushaf_pagination.dart';
import '../components/ayah_marker_widget.dart';

import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';
import 'package:ibad_al_rahmann/features/quran_audio/logic/quran_player/quran_player_cubit.dart';

class OptionalMushafPageWidget extends StatefulWidget {
  final int pageNumber;
  final bool isZoomEnabled;
  final int? startSuraNumber;
  final int? startAyah;
  final int? endSuraNumber;
  final int? endAyah;
  final bool showHeader;
  final bool showPageNumber;
  final Color? textColorOverride;
  final Color? paperColorOverride;
  final bool isSeamlessScroll;

  final VoidCallback? onPageLoaded;

  const OptionalMushafPageWidget({
    super.key,
    required this.pageNumber,
    this.isZoomEnabled = true,
    this.startSuraNumber,
    this.startAyah,
    this.endSuraNumber,
    this.endAyah,
    this.showHeader = true,
    this.showPageNumber = true,
    this.textColorOverride,
    this.paperColorOverride,
    this.isSeamlessScroll = false,
    this.isLandscape = false,
    this.onPageLoaded,
  });

  static bool shouldUseDarkPaper({
    required bool darkTheme,
    required bool hasTajweed,
  }) => darkTheme && !hasTajweed;

  static bool shouldForceLightPaper({
    required bool darkTheme,
    required bool hasTajweed,
  }) => darkTheme && hasTajweed;

  static bool canRenderFromCachedPage({
    required bool hasLines,
    required bool hasWords,
    required bool fontLoaded,
  }) => hasLines && hasWords && fontLoaded;

  final bool isLandscape;

  @override
  State<OptionalMushafPageWidget> createState() =>
      _OptionalMushafPageWidgetState();
}

class _OptionalMushafPageWidgetState extends State<OptionalMushafPageWidget>
    with AutomaticKeepAliveClientMixin {
  // Light cache (Yousef 2026-12-21): do not keep every visited page's
  // widget/render tree alive forever. Page data lives in the bounded
  // sync LRU cache, so returning to a page rebuilds instantly with no
  // DB/font reload, while memory stays flat however far he swipes.
  @override
  bool get wantKeepAlive => false;

  List<PageLine>? _pageLines;
  Map<int, List<QuranWord>> _lineWordsMap = {};
  String? _error;
  QuranWord? _selectedWord;
  String? _fontFamily;
  bool _isLoading = true; // Gets overridden synchronously if cache hits
  final ScrollController _scrollController = ScrollController();
  final TransformationController _transformationController =
      TransformationController();
  bool _isAtBottom = false;
  bool _isZoomed = false;
  int _loadEpoch = 0;
  final MushafFormatRepository _formatRepository =
      MushafFormatRepository.instance;

  Timer? _bookmarkHighlightTimer;

  // Personal Mushaf: repaint the page when mistakes change (a word was
  // marked / edited / deleted) so the red highlight appears immediately.
  VoidCallback? _mistakesChangedListener;

  @override
  void initState() {
    super.initState();
    _formatRepository.selectionRevision.addListener(_onFormatChanged);
    _fontFamily = FontsHelper.getFontFamily(widget.pageNumber);
    _loadLinesAndWords();
    _scrollController.addListener(_onScroll);
    if (MushafMistakeService.isInitialized) {
      _mistakesChangedListener = () {
        if (mounted) setState(() {});
      };
      MushafMistakeService.listenable().addListener(_mistakesChangedListener!);
    }
  }

  @override
  void didUpdateWidget(covariant OptionalMushafPageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber) {
      _fontFamily = FontsHelper.getFontFamily(widget.pageNumber);
      _loadLinesAndWords();
    }
  }

  void _onFormatChanged() {
    _loadEpoch++;
    _fontFamily = _formatRepository.fontFamily(widget.pageNumber);
    _pageLines = null;
    _lineWordsMap = {};
    _error = null;
    _isLoading = true;
    if (mounted) {
      setState(() {});
      _loadLinesAndWords();
    }
  }

  void _onScroll() {
    final bool atBottom =
        _scrollController.position.pixels >=
        (_scrollController.position.maxScrollExtent - 20);

    if (atBottom != _isAtBottom) {
      setState(() {
        _isAtBottom = atBottom;
      });
    }
  }

  @override
  void dispose() {
    _formatRepository.selectionRevision.removeListener(_onFormatChanged);
    _scrollController.dispose();
    _transformationController.dispose();
    _bookmarkHighlightTimer?.cancel();
    final listener = _mistakesChangedListener;
    if (listener != null && MushafMistakeService.isInitialized) {
      MushafMistakeService.listenable().removeListener(listener);
    }
    super.dispose();
  }

  void _loadLinesAndWords() {
    final epoch = _loadEpoch;
    final formatRevision = _formatRepository.selectionRevision.value;
    final cachedLines = QuranWbwDbHelper.instance.getPageLinesSync(
      widget.pageNumber,
    );
    final cachedWords = QuranWbwDbHelper.instance.getPageWordsSync(
      widget.pageNumber,
    );
    final isFontLoaded = FontsHelper.isFontLoaded(_fontFamily!);

    if (OptionalMushafPageWidget.canRenderFromCachedPage(
      hasLines: cachedLines?.isNotEmpty ?? false,
      hasWords: cachedWords?.isNotEmpty ?? false,
      fontLoaded: isFontLoaded,
    )) {
      _pageLines = cachedLines!;
      final Map<int, List<QuranWord>> lineMap = {};
      for (var word in cachedWords!) {
        final ln = word.lineNumber ?? 1;
        lineMap.putIfAbsent(ln, () => []).add(word);
      }
      _lineWordsMap = lineMap;
      _isLoading = false;
      _preloadNeighbor(widget.pageNumber + 1);
      _preloadNeighbor(widget.pageNumber - 1);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPageLoaded?.call();
      });
      return;
    }

    // Async slow path
    _isLoading = true;
    _fetchAsync(epoch, formatRevision);
  }

  Future<void> _fetchAsync(int epoch, int formatRevision) async {
    if (!mounted) return;

    // Trigger neighbor preloading immediately in parallel
    _preloadNeighbor(widget.pageNumber + 1);
    _preloadNeighbor(widget.pageNumber - 1);

    try {
      await Future.wait([
        FontsHelper.loadFontFromFamily(_fontFamily!),
        _fetchDbData(formatRevision),
      ]);

      if (mounted &&
          epoch == _loadEpoch &&
          (_pageLines?.isEmpty ?? true) &&
          formatRevision == _formatRepository.selectionRevision.value) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (mounted &&
            epoch == _loadEpoch &&
            formatRevision == _formatRepository.selectionRevision.value) {
          await _fetchDbData(formatRevision);
        }
      }

      if (mounted && epoch == _loadEpoch) {
        setState(() {
          _isLoading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onPageLoaded?.call();
        });
        // Preload a bit further in the background
        _preloadNeighbor(widget.pageNumber + 2);
      }
    } catch (e) {
      if (mounted && epoch == _loadEpoch) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  void _preloadNeighbor(int page) async {
    if (page < 1 || page > MushafPagination.pageCount) return;
    try {
      final family = FontsHelper.getFontFamily(page);
      if (!FontsHelper.isFontLoaded(family)) {
        await FontsHelper.loadFontFromFamily(family);
      }
      await QuranWbwDbHelper.instance.getPageLines(page);
      await QuranWbwDbHelper.instance.getPageWords(page);
    } catch (e) {
      debugPrint('Error preloading neighbor page: $e');
    }
  }

  Future<void> _fetchDbData(int formatRevision) async {
    final lines = await QuranWbwDbHelper.instance.getPageLines(
      widget.pageNumber,
    );
    final words = await QuranWbwDbHelper.instance.getPageWords(
      widget.pageNumber,
    );

    final Map<int, List<QuranWord>> lineMap = {};
    for (var word in words) {
      final ln = word.lineNumber ?? 1;
      lineMap.putIfAbsent(ln, () => []).add(word);
    }

    if (mounted &&
        formatRevision == _formatRepository.selectionRevision.value) {
      _pageLines = lines;
      _lineWordsMap = lineMap;
    }
  }

  Future<void> _onWordLongPressed(
    BuildContext context,
    VersePlayerCubit playerCubit,
    QuranWord word,
  ) async {
    if (word.suraNumber == null ||
        word.ayahNumber == null ||
        word.suraNumber == 0 ||
        word.ayahNumber == 0) {
      return;
    }
    // Wird/Kahf reading is tasmie' by default; plain mushaf is reading.
    var defaultMistakeContext = MistakeContext.reading;
    try {
      final quranState = context.read<QuranCubit>().state;
      if (quranState.isWirdMode || quranState.isKahfMode) {
        defaultMistakeContext = MistakeContext.recitation;
      }
    } catch (_) {
      // No QuranCubit ancestor (export capture) — keep reading.
    }
    // An active verse audio session owns taps until it is explicitly ended.
    // This also covers paused/hidden player UI; do not open another verse
    // menu. Exception (Personal Mushaf, 2026-12-16): marking a mistake
    // during tasmie'/listening must work across the whole mushaf, so a
    // long-press with a marking mode on opens ONLY the mistake editor —
    // it never calls setVerse, so the audio session is untouched.
    if (playerCubit.hasAudioSession) {
      if (MushafMistakeService.isInitialized &&
          MushafMistakeService.isMarkingEnabled &&
          MushafMistakeService.isWordMarkable(
            surah: word.suraNumber!,
            ayah: word.ayahNumber!,
            position: word.position,
          )) {
        await MistakeEditorSheet.show(
          context,
          word: word,
          defaultContext: defaultMistakeContext,
        );
      }
      return;
    }

    setState(() {
      _selectedWord = word;
    });

    playerCubit.setVerse(
      surahNumber: word.suraNumber!,
      verseNumber: word.ayahNumber!,
      fontFamily: 'UthmanicHafs',
      verse:
          "${getVerse(word.suraNumber!, word.ayahNumber!)} ${getVerseEndSymbol(word.ayahNumber!)}",
    );

    final themeState = context.read<ThemeCubit>().state;
    final bool isDark = widget.paperColorOverride != null
        ? widget.paperColorOverride!.computeLuminance() < 0.4
        : (themeState.mode == ThemeMode.dark);

    await showModalBottomSheet(
      context: context,
      barrierColor: Colors.black38,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return BlocProvider.value(
          value: playerCubit,
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.of(context).viewInsets.bottom + 16,
                  ),
                  child: VerseBottomSheet(
                    isDarkOverride: isDark,
                    pageNumber: widget.pageNumber,
                    // Personal Mushaf: pass the word identity (position /
                    // wordId) so the sheet can offer "علّم خطأ" for it.
                    word: word,
                    defaultMistakeContext: defaultMistakeContext,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (mounted) {
      if (!playerCubit.state.showed && !playerCubit.player.playing) {
        playerCubit.hide();
      }
      setState(() {
        _selectedWord = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_error != null) {
      return Center(
        child: Text(
          'Error: $_error',
          style: const TextStyle(fontFamily: AppConsts.cairo),
        ),
      );
    }
    if (_isLoading) {
      return AppSkeleton.quranPage();
    }
    if (_pageLines == null || _pageLines!.isEmpty) {
      return const Center(
        child: Text(
          'No lines found for this page.',
          style: TextStyle(fontFamily: AppConsts.cairo),
        ),
      );
    }

    final playerState = context.select<VersePlayerCubit, VersePlayerState>(
      (cubit) => cubit.state,
    );
    final playingVerse = playerState.currentVerse;
    final activeWordIndex = playerState.activeWordIndex;
    final surahPlayer = context.watch<QuranPlayerCubit>();
    final isFullSurahPlaybackActive =
        surahPlayer.player.playing && surahPlayer.selectedSurah != null;
    final activePlaybackSurah = isFullSurahPlaybackActive
        ? surahPlayer.selectedSurah
        : playingVerse?.surahNumber;
    final activePlaybackAyah = isFullSurahPlaybackActive
        ? surahPlayer.activeVerseNumber
        : playingVerse?.verseNumber;
    final activePlaybackWordIndex = isFullSurahPlaybackActive
        ? surahPlayer.activeWordIndex
        : activeWordIndex;
    final isWbwMode = context.select<VersePlayerCubit, bool>(
      (cubit) => cubit.isHighlightWordByWord,
    );
    // Read the navigation-highlight coordinates set by Fehres / bookmarks.
    final navHighlightSurah = context.select<QuranCubit, int?>(
      (cubit) => cubit.state.highlightedSurah,
    );
    final navHighlightAyah = context.select<QuranCubit, int?>(
      (cubit) => cubit.state.highlightedAyah,
    );

    // Schedule a clear for the nav highlight after 8 s so it doesn't stick.
    if (navHighlightSurah != null) {
      _bookmarkHighlightTimer?.cancel();
      _bookmarkHighlightTimer = Timer(const Duration(seconds: 8), () {
        if (mounted) {
          context.read<QuranCubit>().clearHighlightedVerse();
        }
      });
    }
    final isPage1or2 = widget.pageNumber <= 2;

    // Robustly detect all distinct surahs for this page
    final List<int> detectedSurahs = [];
    for (var line in _pageLines!) {
      if (line.surahNumber != null && line.surahNumber != 0) {
        if (!detectedSurahs.contains(line.surahNumber!)) {
          detectedSurahs.add(line.surahNumber!);
        }
      }
      final words = _lineWordsMap[line.lineNumber];
      if (words != null && words.isNotEmpty) {
        for (var w in words) {
          if (w.suraNumber != null && w.suraNumber != 0) {
            if (!detectedSurahs.contains(w.suraNumber!)) {
              detectedSurahs.add(w.suraNumber!);
            }
          }
        }
      }
    }

    int surahNum = detectedSurahs.isNotEmpty ? detectedSurahs.first : 1;
    final List<int> pageSurahs = detectedSurahs.isNotEmpty
        ? detectedSurahs
        : [1];
    int verseNum = 1;

    // Determine verseNum for the first available ayah line to help with Juz calculation
    final firstAyahLine = _pageLines!.firstWhere(
      (l) => l.lineType == 'ayah',
      orElse: () => _pageLines!.first,
    );
    if (_lineWordsMap.isNotEmpty &&
        _lineWordsMap[firstAyahLine.lineNumber]?.isNotEmpty == true) {
      verseNum = _lineWordsMap[firstAyahLine.lineNumber]!.first.ayahNumber ?? 1;
    }

    bool isWordInRange(int wSura, int wAyah) {
      if (widget.startSuraNumber == null ||
          widget.startAyah == null ||
          widget.endSuraNumber == null ||
          widget.endAyah == null) {
        return true;
      }
      int wordIndex = wSura * 1000 + wAyah;
      int startIndex = widget.startSuraNumber! * 1000 + widget.startAyah!;
      int endIndex = widget.endSuraNumber! * 1000 + widget.endAyah!;
      return wordIndex >= startIndex && wordIndex <= endIndex;
    }

    final themeState = context.watch<ThemeCubit>().state;
    final bool? hasDarkOverride = widget.paperColorOverride != null
        ? widget.paperColorOverride!.computeLuminance() < 0.5
        : null;
    final bool isDarkInner =
        hasDarkOverride ?? (themeState.mode == ThemeMode.dark);

    final quranThemeEarly = Theme.of(context).extension<QuranThemeColors>();
    final bool hasTajweed = _formatRepository.current.hasTajweed;
    final bool forceLightPaper = OptionalMushafPageWidget.shouldForceLightPaper(
      darkTheme: isDarkInner,
      hasTajweed: hasTajweed,
    );
    final bool useDarkPaper = OptionalMushafPageWidget.shouldUseDarkPaper(
      darkTheme: isDarkInner,
      hasTajweed: hasTajweed,
    );
    final Color effectivePaperColor = forceLightPaper
        ? (quranThemeEarly?.paperColorLight ?? Colors.white)
        : widget.paperColorOverride ??
              (useDarkPaper
                  ? (quranThemeEarly?.paperColorDark ?? Colors.white)
                  : (quranThemeEarly?.paperColorLight ?? Colors.white));
    final Color? effectiveTextColorOverride = forceLightPaper
        ? null
        : widget.textColorOverride;
    final bool isDarkPaper = effectivePaperColor.computeLuminance() < 0.5;

    Color headerTextColor =
        effectiveTextColorOverride ??
        (isDarkPaper ? Colors.white : Colors.black);

    final int juzNum = getJuzNumber(surahNum, verseNum == 0 ? 1 : verseNum);
    final bool isTablet = context.isTablet;
    final String hizbText = OptionalMushafHizbData.labelForPage(
      widget.pageNumber,
    );
    final bool showHeaderBar = widget.showHeader && !isPage1or2;

    final headerBar = showHeaderBar
        ? Container(
            width: double.infinity,
            color: Colors.transparent,
            padding: EdgeInsets.only(
              right: isTablet ? 32 : 22,
              left: isTablet ? 24 : 16,
              top: 4,
              bottom: 4,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Right side in RTL: Juz Number + Hizb badge
                Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            'juz${juzNum.toString().padLeft(3, '0')}',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontFamily: AppConsts.quranCommon,
                              color: headerTextColor,
                              fontSize: hizbText.isNotEmpty
                                  ? (isTablet ? 24 : 18)
                                  : (isTablet ? 28 : 20),
                              height: 1.0,
                            ),
                          ),
                          if (hizbText.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: QuranColors.mushafGold(
                                    effectivePaperColor,
                                  ).withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  hizbText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                    color: QuranColors.mushafGold(
                                      effectivePaperColor,
                                    ),
                                    fontSize: isTablet ? 12 : 9.5,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Left side in RTL: Surah Name(s)
                Flexible(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: pageSurahs.length > 1
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: pageSurahs.map((sNum) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  child: Text(
                                    'surah${sNum.toString().padLeft(3, '0')}',
                                    style: TextStyle(
                                      fontFamily: 'SurahNames',
                                      color: headerTextColor,
                                      fontSize: isTablet ? 26 : 20,
                                      height: 1.0,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          )
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'surah${surahNum.toString().padLeft(3, '0')}',
                              style: TextStyle(
                                fontFamily: 'SurahNames',
                                color: headerTextColor,
                                fontSize: isTablet ? 28 : 22,
                                height: 1.0,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          )
        : const SizedBox.shrink();

    final bool isMinimized = !widget.showHeader && !isPage1or2;

    final versesColumn = LayoutBuilder(
      builder: (context, constraints) {
        final bool hasBoundedHeightInner = constraints.hasBoundedHeight;

        return Column(
          mainAxisAlignment: isPage1or2
              ? MainAxisAlignment.center
              : MainAxisAlignment.spaceBetween,
          mainAxisSize: MainAxisSize.max,
          crossAxisAlignment: isPage1or2
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.stretch,
          children: List.generate(15, (i) {
            final lineNumber = i + 1;
            final PageLine? lineRule = _pageLines!
                .where((l) => l.lineNumber == lineNumber)
                .firstOrNull;

            if (lineRule == null) {
              return (isPage1or2 ||
                      widget.isLandscape ||
                      !hasBoundedHeightInner)
                  ? const SizedBox.shrink()
                  : const Expanded(child: SizedBox.shrink());
            }

            if (isPage1or2 && lineRule.lineType == 'ayah') {
              final lineWords = _lineWordsMap[lineNumber] ?? [];
              if (lineWords.isEmpty) return const SizedBox.shrink();
            }

            Widget lineContent;

            if (lineRule.lineType == 'surah_name') {
              int hSura = lineRule.surahNumber ?? 1;
              bool isVisible;
              if (widget.startSuraNumber == null ||
                  widget.endSuraNumber == null) {
                isVisible = true;
              } else {
                isVisible =
                    hSura >= widget.startSuraNumber! &&
                    hSura <= widget.endSuraNumber!;
              }
              Widget header = FullHeaderWidget(
                surahNumber: hSura,
                color: headerTextColor,
              );
              if (!isVisible) {
                if (widget.isSeamlessScroll) return const SizedBox.shrink();
                header = Opacity(opacity: 0.0, child: header);
              }

              header = FittedBox(fit: BoxFit.scaleDown, child: header);

              final double headerH = isPage1or2
                  ? (isMinimized ? 60.h : 85.h)
                  : (isMinimized ? 65.h : 90.h);

              lineContent =
                  (widget.isLandscape || isPage1or2 || !hasBoundedHeightInner)
                  ? SizedBox(
                      height: headerH,
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom: isPage1or2 ? 0.0 : 4.0,
                          top: isPage1or2 ? 2.0 : 4.0,
                        ),
                        child: header,
                      ),
                    )
                  : header;
            } else if (lineRule.lineType == 'basmallah') {
              int bSura = lineRule.surahNumber ?? surahNum;
              bool isVisible;
              if (widget.startSuraNumber == null ||
                  widget.endSuraNumber == null) {
                isVisible = true;
              } else {
                // Fix: If we are in a specific range (Wird/Kahf), and this page is within
                // that range, we should generally show the basmallah if it's there.
                isVisible =
                    bSura >= widget.startSuraNumber! &&
                    bSura <= widget.endSuraNumber!;

                // Special case: if the page is inside the range, don't hide the basmallah
                // that introduces the surah.
                if (widget.pageNumber >= 1 &&
                    widget.pageNumber <= MushafPagination.pageCount) {
                  isVisible =
                      true; // Trust the database if the page is being rendered
                }
              }
              Widget basmallah = Basmallah(
                isFull: true,
                color: headerTextColor,
                widthMultiplier: isPage1or2 ? 0.70 : null,
              );
              if (!isVisible) {
                if (widget.isSeamlessScroll) return const SizedBox.shrink();
                basmallah = Opacity(opacity: 0.0, child: basmallah);
              }

              final double basmallahH = isPage1or2
                  ? (isMinimized ? 30.h : 50.h)
                  : (isMinimized ? 42.h : 60.h);

              lineContent =
                  (widget.isLandscape || isPage1or2 || !hasBoundedHeightInner)
                  ? SizedBox(
                      height: basmallahH,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: isPage1or2 ? 0.0 : 4.0,
                        ),
                        child: FittedBox(fit: BoxFit.contain, child: basmallah),
                      ),
                    )
                  : FittedBox(fit: BoxFit.contain, child: basmallah);
            } else {
              final lineWords = _lineWordsMap[lineNumber] ?? [];
              if (widget.isSeamlessScroll) {
                bool hasVisibleWord = false;
                for (var w in lineWords) {
                  int currentWSura = w.suraNumber ?? surahNum;
                  int currentWAyah = w.ayahNumber ?? 0;
                  if (isWordInRange(currentWSura, currentWAyah)) {
                    hasVisibleWord = true;
                    break;
                  }
                }
                if (!hasVisibleWord) {
                  return (isPage1or2 || !hasBoundedHeightInner)
                      ? const SizedBox.shrink()
                      : const Expanded(child: SizedBox.shrink());
                }
              }
              final PageLine? nextLineRule = _pageLines!
                  .where((l) => l.lineNumber == lineNumber + 1)
                  .firstOrNull;

              final bool isLastLineOfSurah =
                  nextLineRule != null &&
                  (nextLineRule.lineType == 'surah_name' ||
                      (nextLineRule.surahNumber != null &&
                          lineRule.surahNumber != null &&
                          nextLineRule.surahNumber! > lineRule.surahNumber!));

              final bool shouldCenter =
                  isPage1or2 || lineRule.isCentered || isLastLineOfSurah;

              final double canvasFontSize = isPage1or2
                  ? (context.isTablet ? 90.0 : 42.0)
                  : 125.0;
              final bool isUnicodeFont =
                  _formatRepository.current.fontMode == 'unicode_single';

              Widget row = Directionality(
                textDirection: TextDirection.rtl,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: Row(
                    mainAxisSize: shouldCenter
                        ? MainAxisSize.min
                        : MainAxisSize.max,
                    mainAxisAlignment: shouldCenter
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: () {
                      final List<Widget> rowChildren = [];
                      for (int wIdx = 0; wIdx < lineWords.length; wIdx++) {
                        final word = lineWords[wIdx];

                        final int currentWSura = word.suraNumber ?? surahNum;
                        final int currentWAyah = word.ayahNumber ?? 0;
                        final bool isVisible = isWordInRange(
                          currentWSura,
                          currentWAyah,
                        );

                        final bool isPlayingThisAyah =
                            activePlaybackSurah == currentWSura &&
                            activePlaybackAyah == currentWAyah;

                        final bool isSelectedOrNav =
                            (_selectedWord != null &&
                                (_selectedWord!.suraNumber ?? surahNum) ==
                                    currentWSura &&
                                (_selectedWord!.ayahNumber ?? 0) ==
                                    currentWAyah) ||
                            (navHighlightSurah != null &&
                                navHighlightAyah != null &&
                                currentWSura == navHighlightSurah &&
                                currentWAyah == navHighlightAyah);

                        // Is this individual word currently playing in Word-by-Word mode?
                        final bool isWordActive =
                            isPlayingThisAyah &&
                            isWbwMode &&
                            activePlaybackWordIndex != null &&
                            word.position == activePlaybackWordIndex;

                        // When in Word-by-Word mode with valid word timing, do NOT highlight whole verse
                        // In word-by-word mode, a missing timing index is a
                        // separator/transition, not permission to paint the whole ayah.
                        final bool isVerseHighlighted =
                            isPlayingThisAyah && !isWbwMode;

                        final bool isMarkerHighlighted =
                            (isVerseHighlighted ||
                            isSelectedOrNav ||
                            isWordActive);

                        Color textColor =
                            effectiveTextColorOverride ??
                            (isDarkPaper ? Colors.white : Colors.black);

                        if (!isVisible) textColor = Colors.transparent;

                        bool isLastWordOfAyah = false;
                        if (currentWAyah != 0) {
                          if (wIdx < lineWords.length - 1) {
                            if (lineWords[wIdx + 1].ayahNumber !=
                                currentWAyah) {
                              isLastWordOfAyah = true;
                            }
                          } else {
                            final nextLineWords = _lineWordsMap[lineNumber + 1];
                            if (nextLineWords != null &&
                                nextLineWords.isNotEmpty) {
                              if (nextLineWords.first.ayahNumber !=
                                  currentWAyah) {
                                isLastWordOfAyah = true;
                              }
                            } else {
                              isLastWordOfAyah = true;
                            }
                          }
                        }

                        if (isLastWordOfAyah) {
                          // Modestly smaller marker + spacing (Yousef, screenshot review).
                          final double sizeMultiplier = isPage1or2
                              ? 0.98
                              : 1.62;
                          final double fontMultiplier = isPage1or2
                              ? 0.325
                              : 0.365;

                          final double markerSize =
                              canvasFontSize * sizeMultiplier;
                          final double markerFontSize =
                              canvasFontSize * fontMultiplier;

                          Widget marker = Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2.0,
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isMarkerHighlighted && isVisible
                                    ? const Color(0xFFE5A93C).withValues(
                                        alpha: isDarkPaper ? 0.55 : 0.45,
                                      )
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(markerSize),
                              ),
                              child: AyahMarkerWidget(
                                ayahNumber: currentWAyah,
                                size: markerSize,
                                fontSize: markerFontSize,
                                numberColor: isDarkPaper
                                    ? const Color(0xFFFFF8E1)
                                    : const Color(0xFF3E2723),
                              ),
                            ),
                          );
                          if (!isVisible) {
                            marker = Opacity(opacity: 0.0, child: marker);
                          }
                          // The ayah marker replaces the final word widget, so
                          // give it the same tap/long-press semantics as words.
                          rowChildren.add(
                            GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onLongPress: () {
                                if (isVisible) {
                                  _onWordLongPressed(
                                    context,
                                    context.read<VersePlayerCubit>(),
                                    word,
                                  );
                                }
                              },
                              child: marker,
                            ),
                          );
                        } else {
                          if (word.text.trim().isNotEmpty) {
                            rowChildren.add(
                              GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onLongPress: () {
                                  if (isVisible) {
                                    _onWordLongPressed(
                                      context,
                                      context.read<VersePlayerCubit>(),
                                      word,
                                    );
                                  }
                                },
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isUnicodeFont
                                        ? canvasFontSize * 0.06
                                        : 0,
                                  ),
                                  child: () {
                                    // Personal Mushaf: a marked word is painted
                                    // RED. Only when a mode is on; otherwise
                                    // rendering is exactly as before. The
                                    // ayah-end ornament never reaches this
                                    // branch (it renders as the marker above),
                                    // so it can never be red. Tashkeel
                                    // mistakes paint only the diacritics red
                                    // (see MushafWordText); every other type
                                    // keeps the red background.
                                    final List<MistakeModel> wordMistakes =
                                        isVisible &&
                                            word.position != null &&
                                            MushafMistakeService
                                                .isInitialized &&
                                            MushafMistakeService
                                                .isMarkingEnabled
                                        ? MushafMistakeService.getMistakesForWord(
                                            currentWSura,
                                            currentWAyah,
                                            word.position!,
                                          )
                                        : const <MistakeModel>[];
                                    // The Unicode word is only looked up for
                                    // marked words — it gates the precise
                                    // per-letter/tashkeel red rendering in
                                    // both font modes (coloured spans in
                                    // Unicode mode, scoped overlay segments
                                    // in PUA mode; null in the six
                                    // split-exception ayahs, where the
                                    // whole-word background stays).
                                    final String? unicodeWord =
                                        wordMistakes.isNotEmpty
                                        ? MushafMistakeService.unicodeWordFor(
                                            currentWSura,
                                            currentWAyah,
                                            word.position!,
                                          )
                                        : null;
                                    final bool unicodeWordKnown =
                                        unicodeWord != null;
                                    return MushafWordText(
                                      wordText: word.text,
                                      baseStyle: const TextStyle(height: 1.0)
                                          .copyWith(
                                            fontFamily: _fontFamily,
                                            fontSize: canvasFontSize,
                                            color: textColor,
                                            fontWeight: isWordActive
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                          ),
                                      mistakes: wordMistakes,
                                      isUnicodeFont: isUnicodeFont,
                                      unicodeWordKnown: unicodeWordKnown,
                                      unicodeWord: unicodeWord,
                                      isWordActive: isWordActive,
                                      isVerseHighlighted: isVerseHighlighted,
                                      isSelectedOrNav: isSelectedOrNav,
                                      isVisible: isVisible,
                                      isDarkPaper: isDarkPaper,
                                    );
                                  }(),
                                ),
                              ),
                            );
                          }
                        }
                      }
                      return rowChildren;
                    }(),
                  ),
                ),
              );

              if (isPage1or2) {
                lineContent = Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: widget.pageNumber == 2 ? 8.0 : 8.0,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    child: row,
                  ),
                );
              } else {
                lineContent = LayoutBuilder(
                  builder: (ctx, lc) {
                    final double w = lc.maxWidth.isFinite
                        ? lc.maxWidth
                        : 1000.0;
                    return FittedBox(
                      fit: shouldCenter ? BoxFit.scaleDown : BoxFit.fitWidth,
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: w),
                        child: row,
                      ),
                    );
                  },
                );
              }
            }

            Widget result = lineContent;
            if (!isPage1or2 && hasBoundedHeightInner) {
              result = Expanded(child: result);
            }
            return result;
          }),
        );
      },
    );

    final pageContent = LayoutBuilder(
      builder: (context, constraints) {
        final double screenWidth = constraints.maxWidth;
        final double screenHeight = constraints.maxHeight > 0
            ? constraints.maxHeight
            : MediaQuery.of(context).size.height;
        final bool hasBoundedHeight = constraints.hasBoundedHeight;
        final bool isTablet = context.isTablet;

        // On tablet: use full available width; on phone: cap at 650 logical pixels
        final double maxWidthAllowed = isTablet
            ? screenWidth
            : (widget.isLandscape ? screenWidth : 650.0);
        final double baseWidth = screenWidth > maxWidthAllowed
            ? maxWidthAllowed
            : screenWidth;

        // On tablet, the margin slider is the ONLY padding — no extra sidePadding
        final double sidePadding = screenWidth > maxWidthAllowed
            ? ((screenWidth - maxWidthAllowed) / 2)
            : (widget.isLandscape ? 0.0 : (isTablet ? 0.0 : 2.0));

        final double margin = context.select<QuranCubit, double>(
          (c) => c.state.quranPageMargin,
        );

        Widget textColumnWithMargin = Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: versesColumn,
        );

        // On tablet: use the actual screen aspect ratio so the FittedBox doesn't
        // shrink the text trying to fit an arbitrary 1.95 multiplier that was
        // designed for phone portrait dimensions.
        final double pageAspectHeight = isTablet
            ? (hasBoundedHeight && screenHeight > 0
                  ? screenHeight
                  : baseWidth * 1.42)
            : baseWidth * 1.95;

        Widget innerContentWithoutMargin = Container(
          width: double.infinity,
          height: double.infinity,
          alignment: Alignment.center,
          child: hasBoundedHeight
              ? FittedBox(
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: baseWidth,
                    height: isPage1or2 ? null : pageAspectHeight,
                    child: isPage1or2
                        ? Center(child: textColumnWithMargin)
                        : textColumnWithMargin,
                  ),
                )
              : SizedBox(
                  width: baseWidth,
                  child: isPage1or2
                      ? Center(child: textColumnWithMargin)
                      : textColumnWithMargin,
                ),
        );

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: sidePadding),
          child: innerContentWithoutMargin,
        );
      },
    );

    final String prefix = widget.isSeamlessScroll
        ? 'vertical'
        : (widget.showHeader ? 'mushaf' : 'min');
    final repaintKey = context.read<QuranCubit>().getPageKey(
      widget.pageNumber,
      contextPrefix: prefix,
    );

    return RepaintBoundary(
      key: repaintKey,
      child: ColoredBox(
        color: effectivePaperColor,
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final double screenWidth = outerConstraints.maxWidth;

            return LayoutBuilder(
              builder: (context, middleConstraints) {
                Widget topBarWidget = widget.showHeader
                    ? SafeArea(
                        top:
                            true, // Restored to prevent camera overlap in fullscreen mode
                        bottom: false,
                        child: !isPage1or2
                            ? headerBar
                            : const SizedBox.shrink(),
                      )
                    : const SizedBox.shrink();

                Widget fullContent;
                if (widget.isLandscape && !widget.isSeamlessScroll) {
                  fullContent = SingleChildScrollView(
                    controller: _scrollController,
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.showHeader) topBarWidget,
                        SizedBox(
                          height:
                              screenWidth *
                              (isPage1or2
                                  ? 1.95
                                  : 1.95), // Fixed height for page 1 & 2
                          child: pageContent,
                        ),
                        if (widget.showPageNumber)
                          SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Align(
                                alignment: widget.pageNumber.isOdd
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Container(
                                    width: 90,
                                    height: 25,
                                    alignment: Alignment.center,
                                    decoration: const BoxDecoration(
                                      image: DecorationImage(
                                        image: AssetImage(
                                          'assets/images/page_numpers.png',
                                        ),
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                                    child: Text(
                                      widget.pageNumber.toArabicNums,
                                      style: const TextStyle(
                                        color: Color(0xFF3E2723),
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                } else {
                  fullContent = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: isPage1or2
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    mainAxisSize: MainAxisSize.max,
                    children: [
                      if (widget.showHeader) topBarWidget,
                      Expanded(
                        child: isPage1or2
                            ? Center(child: pageContent)
                            : pageContent,
                      ),
                      if (widget.showPageNumber)
                        SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Align(
                              alignment: widget.pageNumber.isOdd
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Container(
                                  width: 90,
                                  height: 25,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    image: DecorationImage(
                                      image: AssetImage(
                                        'assets/images/page_numpers.png',
                                      ),
                                      fit: BoxFit.fill,
                                    ),
                                  ),
                                  child: Text(
                                    widget.pageNumber.toArabicNums,
                                    style: const TextStyle(
                                      color: Color(0xFF3E2723),
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      height: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                }

                return InteractiveViewer(
                  transformationController: _transformationController,
                  panEnabled: widget.isZoomEnabled && _isZoomed,
                  scaleEnabled: widget.isZoomEnabled,
                  minScale: 1.0,
                  maxScale: widget.isZoomEnabled ? 3.5 : 1.0,
                  onInteractionUpdate: (details) {
                    if (details.scale != 1.0 && !_isZoomed) {
                      setState(() => _isZoomed = true);
                    }
                  },
                  onInteractionEnd: (details) {
                    if (_transformationController.value.getMaxScaleOnAxis() <=
                        1.0) {
                      setState(() => _isZoomed = false);
                    }
                  },
                  child: fullContent,
                );
              },
            );
          },
        ),
      ),
    );
  }
}
