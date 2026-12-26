part of 'quran_cubit.dart';

class QuranState {
  final QuranLayout layout;
  final int juzNumber;
  final int? currentPage;
  final String? highligthedVerse;

  /// Surah + ayah coordinates for the highlighted verse (set by Fehres / bookmark navigation).
  final int? highlightedSurah;
  final int? highlightedAyah;

  final bool isWirdMode;
  final bool isKahfMode;
  final String? khatmaId;
  final int? wirdStartPage;
  final int? targetEndPage;
  final int? wirdIndex;

  final bool isAutoScrolling;

  /// Color for the regular Mushaf pages (independent of app theme).
  final Color? quranPaperColor;

  /// Color for the Wird Mushaf pages (independent of app theme and quranPaperColor).
  final Color? wirdPaperColor;

  /// Color for the Kahf Mushaf pages.
  final Color? kahfPaperColor;

  /// Auto-scroll pace in seconds per page (3 fastest .. 90 slowest),
  /// persisted across sessions and shared by every reader.
  final double autoScrollSecondsPerPage;
  final bool isAutoScrollPaused;

  /// Auto-scroll reached the last page; the control bar shows the
  /// end state (restart / wird completion) instead of stopping silently.
  final bool autoScrollFinished;

  /// Horizontal margin (in logical pixels) added to each Mushaf page side.
  final double quranPageMargin;

  /// Whether we are currently exporting an HD image (used to adjust font sizes).
  final bool isExporting;

  QuranState({
    required this.layout,
    required this.juzNumber,
    this.currentPage,
    this.highligthedVerse,
    this.isWirdMode = false,
    this.isKahfMode = false,
    this.khatmaId,
    this.wirdStartPage,
    this.targetEndPage,
    this.wirdIndex,
    this.isAutoScrolling = false,
    this.quranPaperColor,
    this.wirdPaperColor,
    this.kahfPaperColor,
    this.autoScrollSecondsPerPage = 45,
    this.isAutoScrollPaused = false,
    this.autoScrollFinished = false,
    this.highlightedSurah,
    this.highlightedAyah,
    this.quranPageMargin = 16.0,
    this.isExporting = false,
  });

  QuranState copyWith({
    QuranLayout? layout,
    int? juzNumber,
    int? currentPage,
    String? highligthedVerse,
    bool clearHighligthedVerse = false,
    int? highlightedSurah,
    int? highlightedAyah,
    bool? isWirdMode,
    bool? isKahfMode,
    String? khatmaId,
    int? wirdStartPage,
    int? targetEndPage,
    int? wirdIndex,
    bool? isAutoScrolling,
    Color? quranPaperColor,
    bool clearPaperColor = false,
    Color? wirdPaperColor,
    bool clearWirdColor = false,
    Color? kahfPaperColor,
    bool clearKahfColor = false,
    double? autoScrollSecondsPerPage,
    bool? isAutoScrollPaused,
    bool? autoScrollFinished,
    double? quranPageMargin,
    bool? isExporting,
  }) {
    return QuranState(
      layout: layout ?? this.layout,
      juzNumber: juzNumber ?? this.juzNumber,
      currentPage: currentPage ?? this.currentPage,
      highligthedVerse: clearHighligthedVerse
          ? null
          : (highligthedVerse ?? this.highligthedVerse),
      highlightedSurah: clearHighligthedVerse
          ? null
          : (highlightedSurah ?? this.highlightedSurah),
      highlightedAyah: clearHighligthedVerse
          ? null
          : (highlightedAyah ?? this.highlightedAyah),
      isWirdMode: isWirdMode ?? this.isWirdMode,
      isKahfMode: isKahfMode ?? this.isKahfMode,
      khatmaId: khatmaId ?? this.khatmaId,
      wirdStartPage: wirdStartPage ?? this.wirdStartPage,
      targetEndPage: targetEndPage ?? this.targetEndPage,
      wirdIndex: wirdIndex ?? this.wirdIndex,
      isAutoScrolling: isAutoScrolling ?? this.isAutoScrolling,
      quranPaperColor: clearPaperColor
          ? null
          : (quranPaperColor ?? this.quranPaperColor),
      wirdPaperColor: clearWirdColor
          ? null
          : (wirdPaperColor ?? this.wirdPaperColor),
      kahfPaperColor: clearKahfColor
          ? null
          : (kahfPaperColor ?? this.kahfPaperColor),
      autoScrollSecondsPerPage:
          autoScrollSecondsPerPage ?? this.autoScrollSecondsPerPage,
      isAutoScrollPaused: isAutoScrollPaused ?? this.isAutoScrollPaused,
      autoScrollFinished: autoScrollFinished ?? this.autoScrollFinished,
      quranPageMargin: quranPageMargin ?? this.quranPageMargin,
      isExporting: isExporting ?? this.isExporting,
    );
  }
}

enum QuranLayout { full, min }
