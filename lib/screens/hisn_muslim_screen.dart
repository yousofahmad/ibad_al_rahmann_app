import 'package:ibad_al_rahmann/core/helpers/arabic_search_helper.dart';
import '../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/helpers/azkar_font_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'dart:convert';

import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class HisnMuslimScreen extends StatefulWidget {
  const HisnMuslimScreen({super.key});

  @override
  State<HisnMuslimScreen> createState() => _HisnMuslimScreenState();
}

class _HisnMuslimScreenState extends State<HisnMuslimScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _allChapters = [];
  List<String> _favoriteChapters = []; // List of titles
  bool _showFavoritesOnly = false;
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Load JSON and Favorites
  Future<void> _loadData() async {
    await Future.wait([_loadHisnData(), _loadFavorites()]);
    setState(() => _isLoading = false);
  }

  Future<void> _loadHisnData() async {
    try {
      String jsonString = await rootBundle.loadString('assets/data/hisn.json');
      Map<String, dynamic> jsonData = json.decode(jsonString);

      List<Map<String, dynamic>> temp = [];
      jsonData.forEach((key, value) {
        temp.add({
          "title": key,
          "text": List<String>.from(value['text']),
          "footnote": List<String>.from(value['footnote'] ?? []),
          // Raddid #8: print-edition chapter number (null for المقدمة).
          // Raddid #4: chapter-level virtue + meaning.
          "number": value['number'] as int?,
          "virtue": value['virtue'] as String? ?? '',
          "meaning": value['meaning'] as String? ?? '',
          "normalizedTitle": ArabicSearchHelper.normalizeArabic(key),
          "normalizedText": List<String>.from(
            value['text'],
          ).map((t) => ArabicSearchHelper.normalizeArabic(t)).toList(),
        });
      });
      _allChapters = temp;
    } catch (e) {
      debugPrint("Error loading Hisn data: $e");
    }
  }

  Future<void> _loadFavorites() async {
    final prefs = CacheHelper.prefs;
    setState(() {
      _favoriteChapters = prefs.getStringList('hisn_favorites') ?? [];
    });
  }

  Future<void> _toggleFavorite(String title) async {
    final prefs = CacheHelper.prefs;
    setState(() {
      if (_favoriteChapters.contains(title)) {
        _favoriteChapters.remove(title);
      } else {
        _favoriteChapters.add(title);
      }
    });
    await prefs.setStringList('hisn_favorites', _favoriteChapters);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Readable gold: pale on dark, deep gold on light (E9CE85 on
    // white is 1.54:1, 7A5A00 is 6.38:1).
    final accent = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;

    // Filter list based on selection and search
    final baseChapters = _showFavoritesOnly
        ? _allChapters
              .where((c) => _favoriteChapters.contains(c['title']))
              .toList()
        : List<Map<String, dynamic>>.from(_allChapters);

    final displayedChapters = _searchQuery.isEmpty
        ? baseChapters
        : baseChapters
              .where(
                (c) =>
                    ArabicSearchHelper.normalizeArabic(
                      c['title'] as String? ?? '',
                    ).contains(
                      ArabicSearchHelper.normalizeArabic(_searchQuery),
                    ) ||
                    (c['text'] as List<String>).any(
                      (t) => ArabicSearchHelper.normalizeArabic(t).contains(
                        ArabicSearchHelper.normalizeArabic(_searchQuery),
                      ),
                    ),
              )
              .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _showFavoritesOnly ? 'المفضلة' : 'حصن المسلم',
          style: const TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
            color: AppTokens.warmBlack,
          ),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppTokens.warmBlack),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        actions: [
          // Toggle Favorites Button
          IconButton(
            icon: Icon(
              _showFavoritesOnly ? Icons.list : Icons.favorite,
              color: AppTokens.warmBlack,
            ),
            onPressed: () {
              setState(() {
                _showFavoritesOnly = !_showFavoritesOnly;
              });
            },
            tooltip: _showFavoritesOnly ? "عرض الكل" : "عرض المفضلة",
          ),
          SizedBox(width: 10.w),
        ],
        flexibleSpace: Container(
          decoration: BoxDecoration(
            // Metallic Laz2a gradient + inner light (Yousef 2026-12-20
            // header redesign), dark title text stays readable on it.
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppTokens.goldMetal1,
                AppTokens.goldPale,
                AppTokens.goldDeep,
                AppTokens.cFFFBF5B7,
                AppTokens.goldMetal2,
              ],
              stops: [0, 0.25, 0.5, 0.75, 1],
            ),
            boxShadow: const [
              BoxShadow(
                color: AppTokens.c59B38728,
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(30.r)),
          ),
        ),
      ),
      body: _isLoading
          ? GridView.builder(
              padding: EdgeInsets.all(20.w),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 15.w,
                mainAxisSpacing: 15.h,
                childAspectRatio: 1.1,
              ),
              itemCount: 8,
              itemBuilder: (_, __) => AppSkeleton.gridItem(),
            )
          : Column(
              children: [
                // Search Bar
                Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 4.h),
                  child: TextField(
                    controller: _searchController,
                    textDirection: TextDirection.rtl,
                    onChanged: (val) =>
                        setState(() => _searchQuery = val.trim()),
                    decoration: InputDecoration(
                      hintText: 'ابحث في الأدعية...',
                      hintStyle: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 13.sp,
                      ),
                      hintTextDirection: TextDirection.rtl,
                      prefixIcon: Icon(Icons.search, color: accent),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      contentPadding: EdgeInsets.symmetric(
                        vertical: 8.h,
                        horizontal: 16.w,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(25.r),
                        borderSide: const BorderSide(
                          color: AppTokens.goldBright,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(25.r),
                        borderSide: const BorderSide(
                          color: AppTokens.goldBright,
                          width: 1.5,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(25.r),
                        borderSide: BorderSide(
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                                      ? AppTokens.goldBright
                                      : AppTokens.goldOnLight)
                                  .withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: displayedChapters.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.bookmark_remove_outlined,
                                size: 60.sp,
                                color: accent.withValues(alpha: 0.7),
                              ),
                              SizedBox(height: 10.h),
                              Text(
                                _showFavoritesOnly
                                    ? "لا توجد أدعية مفضلة"
                                    : "لا توجد بيانات",
                                style: TextStyle(
                                  fontFamily: AppConsts.expoArabic,
                                  color: textColor,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(10.w, 20.h, 10.w, 10.h),
                          itemCount: displayedChapters.length,
                          itemBuilder: (context, index) {
                            final chapter = displayedChapters[index];
                            final isFav = _favoriteChapters.contains(
                              chapter['title'],
                            );

                            return GoldCard(
                              // Inner glow per title card (Yousef
                              // 2026-12-20), metallic frame.
                              margin: EdgeInsets.symmetric(vertical: 6.h),
                              borderRadius: BorderRadius.circular(15.r),
                              child: ListTile(
                                title: _searchQuery.isNotEmpty
                                    ? Text.rich(
                                        TextSpan(
                                          children:
                                              ArabicSearchHelper.highlightMatch(
                                                chapter['title'],
                                                _searchQuery,
                                                TextStyle(
                                                  backgroundColor: isDark
                                                      ? const Color(
                                                          0xFFC9A84C,
                                                        ).withValues(
                                                          alpha: 0.45,
                                                        )
                                                      : const Color(
                                                          0xFFFFE082,
                                                        ).withValues(
                                                          alpha: 0.8,
                                                        ),
                                                  color: isDark
                                                      ? AppTokens.cFFFFF8E1
                                                      : AppTokens.cFF4E342E,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                                baseStyle: TextStyle(
                                                  fontFamily:
                                                      AppConsts.expoArabic,
                                                  fontSize: 16.sp,
                                                  fontWeight: FontWeight.bold,
                                                  color: textColor,
                                                ),
                                              ),
                                        ),
                                      )
                                    : Text(
                                        chapter['title'],
                                        style: TextStyle(
                                          fontFamily: AppConsts.expoArabic,
                                          fontSize: 16.sp,
                                          fontWeight: FontWeight.bold,
                                          color: textColor,
                                        ),
                                      ),
                                subtitle: _searchQuery.isNotEmpty
                                    ? Builder(
                                        builder: (context) {
                                          final texts = List<String>.from(
                                            chapter['text'] ?? [],
                                          );
                                          final queryNorm =
                                              ArabicSearchHelper.normalizeArabic(
                                                _searchQuery,
                                              );
                                          final matchingText = texts.firstWhere(
                                            (t) =>
                                                ArabicSearchHelper.normalizeArabic(
                                                  t,
                                                ).contains(queryNorm),
                                            orElse: () => texts.isNotEmpty
                                                ? texts.first
                                                : '',
                                          );
                                          if (matchingText.isEmpty) {
                                            return const SizedBox.shrink();
                                          }
                                          final snippet =
                                              ArabicSearchHelper.getSnippet(
                                                matchingText,
                                                _searchQuery,
                                                contextChars: 90,
                                              );
                                          return Padding(
                                            padding: EdgeInsets.only(top: 4.h),
                                            child: Text.rich(
                                              TextSpan(
                                                children: ArabicSearchHelper.highlightMatch(
                                                  snippet,
                                                  _searchQuery,
                                                  TextStyle(
                                                    backgroundColor: isDark
                                                        ? const Color(
                                                            0xFFC9A84C,
                                                          ).withValues(
                                                            alpha: 0.45,
                                                          )
                                                        : const Color(
                                                            0xFFFFE082,
                                                          ).withValues(
                                                            alpha: 0.8,
                                                          ),
                                                    color: isDark
                                                        ? const Color(
                                                            0xFFFFF8E1,
                                                          )
                                                        : const Color(
                                                            0xFF4E342E,
                                                          ),
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                  baseStyle: TextStyle(
                                                    // Raddid #3: search snippet
                                                    // is dua text, so it follows
                                                    // the chosen azkar font.
                                                    fontFamily:
                                                        AzkarFontHelper.currentFamily(),
                                                    fontSize: 12.5.sp,
                                                    height: 1.4,
                                                    color: textColor.withValues(
                                                      alpha: 0.75,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              textDirection: TextDirection.rtl,
                                            ),
                                          );
                                        },
                                      )
                                    : null,
                                leading: CircleAvatar(
                                  backgroundColor: AppTokens.goldBright,
                                  // Raddid #8: print-edition chapter number in
                                  // Arabic numerals; المقدمة is unnumbered.
                                  child: chapter['number'] != null
                                      ? Text(
                                          (chapter['number'] as int)
                                              .toArabicNums,
                                          style: const TextStyle(
                                            color: AppTokens.warmBlack,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.menu_book,
                                          color: AppTokens.warmBlack,
                                          size: 20,
                                        ),
                                ),
                                // Heart Icon to toggle favorite directly from list
                                trailing: IconButton(
                                  icon: Icon(
                                    isFav
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    color: isFav
                                        ? context.redText
                                        : (isDark
                                              ? AppTokens.goldBright
                                              : AppTokens.goldOnLight),
                                  ),
                                  onPressed: () =>
                                      _toggleFavorite(chapter['title']),
                                ),
                                onTap: () async {
                                  // Wait for result in case user changes favorite status inside detail screen
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => HisnDetailScreen(
                                        title: chapter['title'],
                                        texts: chapter['text'],
                                        footnotes: chapter['footnote'],
                                        number: chapter['number'] as int?,
                                        virtue: chapter['virtue'] as String?,
                                        meaning: chapter['meaning'] as String?,
                                        isFavorite: isFav,
                                        searchQuery: _searchQuery,
                                        onFavoriteToggle: () =>
                                            _toggleFavorite(chapter['title']),
                                      ),
                                    ),
                                  );
                                  // Refresh state to update list if changed inside detail
                                  setState(() {});
                                },
                              ),
                            );
                          },
                        ),
                ), // Expanded
              ],
            ), // Column
    );
  }
}

// ==========================================
// Detail Screen (Updated with Favorites)
// ==========================================
class HisnDetailScreen extends StatefulWidget {
  final String title;
  final List<String> texts;
  final List<String> footnotes;
  final bool isFavorite;
  final VoidCallback onFavoriteToggle;
  final String? searchQuery;
  // Raddid #8: print-edition chapter number (null for المقدمة).
  final int? number;
  // Raddid #4: chapter-level virtue + meaning.
  final String? virtue;
  final String? meaning;

  const HisnDetailScreen({
    super.key,
    required this.title,
    required this.texts,
    required this.footnotes,
    required this.isFavorite,
    required this.onFavoriteToggle,
    this.searchQuery,
    this.number,
    this.virtue,
    this.meaning,
  });

  @override
  State<HisnDetailScreen> createState() => _HisnDetailScreenState();
}

class _HisnDetailScreenState extends State<HisnDetailScreen> {
  late bool _isFav;

  @override
  void initState() {
    super.initState();
    _isFav = widget.isFavorite;
  }

  void _toggle() {
    setState(() {
      _isFav = !_isFav;
    });
    widget.onFavoriteToggle(); // Update parent
  }

  /// Raddid #8: chapter number header — print-edition number in Arabic
  /// numerals. Raddid #4 virtue (الفضل) / meaning (المعنى) are NOT here;
  /// they live in the (i) info sheet, so the detail screen keeps its full
  /// space for the dua text.
  Widget _buildChapterNumberHeader() {
    final accent = Theme.of(context).brightness == Brightness.dark
        ? AppTokens.goldBright
        : AppTokens.goldOnLight;
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Padding(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'الدعاء رقم ${widget.number!.toArabicNums} من حصن المسلم',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 15.sp,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Raddid #4: (i) info sheet for one chapter — virtue (الفضل) + meaning
  /// (المعنى) when present. Gold theme only, no new colors (Rule 9).
  void _showInfoSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Readable gold: pale on dark, deep gold on light (E9CE85 on
    // white is 1.54:1, 7A5A00 is 6.38:1).
    final accent = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;
    final bgColor = isDark ? AppTokens.black : AppTokens.white;
    final footnoteColor = isDark ? AppTokens.grey400 : AppTokens.grey700;
    final hasVirtue = widget.virtue?.isNotEmpty ?? false;
    final hasMeaning = widget.meaning?.isNotEmpty ?? false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTokens.transparent,
      builder: (context) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.6,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.vertical(top: Radius.circular(25.r)),
            border: Border.all(
              color:
                  (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight)
                      .withValues(alpha: 0.3),
              width: 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle bar
              Container(
                margin: EdgeInsets.only(top: 10.h),
                width: 40.w,
                height: 4.h,
                decoration: BoxDecoration(
                  color:
                      (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight)
                          .withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2.r),
                ),
              ),
              // Header
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 15.h, 20.w, 10.h),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.auto_stories_rounded,
                      color: accent,
                      size: 22.sp,
                    ),
                    SizedBox(width: 8.w),
                    Text(
                      "معلومات الدعاء",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontWeight: FontWeight.bold,
                        fontSize: 18.sp,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                color:
                    (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldBright
                            : AppTokens.goldOnLight)
                        .withValues(alpha: 0.15),
                height: 1,
              ),
              // Scrollable content
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 10.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hasVirtue) ...[
                        _buildInfoBlock('الفضل', widget.virtue!, footnoteColor),
                        SizedBox(height: 12.h),
                      ],
                      if (hasMeaning)
                        _buildInfoBlock(
                          'المعنى',
                          widget.meaning!,
                          footnoteColor,
                        ),
                    ],
                  ),
                ),
              ),
              // Close button
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 5.h, 20.w, 20.h),
                child: SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(
                        0xFFE9CE85,
                      ).withValues(alpha: 0.1),
                      foregroundColor: accent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15.r),
                      ),
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      "إغلاق",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontWeight: FontWeight.bold,
                        fontSize: 16.sp,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInfoBlock(String label, String text, Color textColor) {
    final accent = Theme.of(context).brightness == Brightness.dark
        ? AppTokens.goldBright
        : AppTokens.goldOnLight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: accent,
            fontWeight: FontWeight.bold,
            fontSize: 13.sp,
          ),
        ),
        SizedBox(height: 4.h),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 13.sp,
            color: textColor,
            height: 1.6,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Readable gold: pale on dark, deep gold on light (E9CE85 on
    // white is 1.54:1, 7A5A00 is 6.38:1).
    final accent = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;
    final textColor = isDark ? AppTokens.white : AppTokens.cFF2D2D2D;
    final footnoteColor = isDark ? AppTokens.grey400 : AppTokens.grey700;
    final footnoteBgColor = isDark ? AppTokens.black54 : AppTokens.grey50;
    // Raddid #8: chapter number header shown once at the top of the
    // detail screen when the chapter is numbered. Raddid #4 virtue/meaning
    // live in the (i) info sheet instead.
    final hasNumberHeader = widget.number != null;
    // Raddid #4: (i) button shows only when virtue or meaning exists.
    final hasInfoSheet =
        (widget.virtue?.isNotEmpty ?? false) ||
        (widget.meaning?.isNotEmpty ?? false);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          widget.title,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 14.sp,
            fontWeight: FontWeight.bold,
            color: AppTokens.warmBlack,
          ),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppTokens.warmBlack),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        actions: [
          if (hasInfoSheet)
            IconButton(
              icon: const Icon(Icons.info_outline, color: AppTokens.warmBlack),
              onPressed: _showInfoSheet,
            ),
          IconButton(
            icon: Icon(
              _isFav ? Icons.favorite : Icons.favorite_border,
              color: _isFav ? AppTokens.cFF8E0000 : AppTokens.warmBlack,
            ),
            onPressed: _toggle,
          ),
        ],
        flexibleSpace: Container(
          decoration: BoxDecoration(
            // Metallic Laz2a gradient + inner light (Yousef 2026-12-20
            // header redesign), dark title text stays readable on it.
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppTokens.goldMetal1,
                AppTokens.goldPale,
                AppTokens.goldDeep,
                AppTokens.cFFFBF5B7,
                AppTokens.goldMetal2,
              ],
              stops: [0, 0.25, 0.5, 0.75, 1],
            ),
            boxShadow: const [
              BoxShadow(
                color: AppTokens.c59B38728,
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(30.r)),
          ),
        ),
      ),
      body: ListView.separated(
        padding: EdgeInsets.fromLTRB(15.w, 25.h, 15.w, 15.h),
        itemCount: hasNumberHeader
            ? widget.texts.length + 1
            : widget.texts.length,
        separatorBuilder: (context, index) => SizedBox(height: 15.h),
        itemBuilder: (context, index) {
          if (hasNumberHeader && index == 0) {
            return _buildChapterNumberHeader();
          }
          final i = hasNumberHeader ? index - 1 : index;
          String currentFootnote = "";
          if (i < widget.footnotes.length) {
            currentFootnote = widget.footnotes[i];
          }

          return GoldCard(
            borderRadius: BorderRadius.circular(20.r),
            child: Padding(
              padding: EdgeInsets.all(20.w),
              child: Column(
                children: [
                  Text(
                    widget.texts[i],
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      // Raddid #3: dua text follows the font chosen in
                      // settings (Amiri before this setting existed).
                      fontFamily: AzkarFontHelper.currentFamily(),
                      fontSize: 20.sp,
                      height: 1.8,
                      color: textColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  if (currentFootnote.isNotEmpty) ...[
                    Divider(
                      color:
                          (Theme.of(context).brightness == Brightness.dark
                                  ? AppTokens.goldBright
                                  : AppTokens.goldOnLight)
                              .withValues(alpha: 0.3),
                      height: 30.h,
                    ),
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        vertical: 10.h,
                        horizontal: 15.w,
                      ),
                      decoration: BoxDecoration(
                        color: footnoteBgColor,
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: Text(
                        currentFootnote,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 12.sp,
                          color: footnoteColor,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],

                  SizedBox(height: 15.h),
                  // Copy Button Only (Removed individual bookmark button)
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: widget.texts[i]));
                      GoldToast.show(context, "تم النسخ");
                    },
                    borderRadius: BorderRadius.circular(20.r),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 15.w,
                        vertical: 5.h,
                      ),
                      decoration: BoxDecoration(
                        color:
                            (Theme.of(context).brightness == Brightness.dark
                                    ? AppTokens.goldBright
                                    : AppTokens.goldOnLight)
                                .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(15.r),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "نسخ",
                            style: TextStyle(
                              fontFamily: AppConsts.expoArabic,
                              color: accent,
                              fontWeight: FontWeight.bold,
                              fontSize: 12.sp,
                            ),
                          ),
                          SizedBox(width: 5.w),
                          Icon(Icons.copy, size: 16.sp, color: accent),
                        ],
                      ),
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
}
