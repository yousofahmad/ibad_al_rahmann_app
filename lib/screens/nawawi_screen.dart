import 'package:ibad_al_rahmann/core/helpers/arabic_search_helper.dart';
import '../core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter/services.dart';

import 'dart:convert';

import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class NawawiScreen extends StatefulWidget {
  const NawawiScreen({super.key});

  @override
  State<NawawiScreen> createState() => _NawawiScreenState();
}

class _NawawiScreenState extends State<NawawiScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<String> _favoriteHadiths = [];
  bool _showFavoritesOnly = false;
  List<Map<String, dynamic>> _allHadiths = [];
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

  Future<void> _loadData() async {
    await Future.wait([_loadNawawiData(), _loadFavorites()]);
    setState(() => _isLoading = false);
  }

  Future<void> _loadNawawiData() async {
    try {
      String jsonString = await rootBundle.loadString(
        'assets/data/nawawi.json',
      );
      List<dynamic> jsonData = json.decode(jsonString);

      List<Map<String, dynamic>> temp = [];
      for (var item in jsonData) {
        temp.add({
          "title": item['title'],
          "hadith": item['hadith'],
          "description": item['description'],
        });
      }
      _allHadiths = temp;
    } catch (e) {
      debugPrint("Error loading Nawawi data: $e");
    }
  }

  Future<void> _loadFavorites() async {
    final prefs = CacheHelper.prefs;
    setState(() {
      _favoriteHadiths = prefs.getStringList('nawawi_favorites') ?? [];
    });
  }

  Future<void> _toggleFavorite(String title) async {
    final prefs = CacheHelper.prefs;
    setState(() {
      if (_favoriteHadiths.contains(title)) {
        _favoriteHadiths.remove(title);
      } else {
        _favoriteHadiths.add(title);
      }
    });
    await prefs.setStringList('nawawi_favorites', _favoriteHadiths);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Readable gold: pale on dark, deep gold on light (E9CE85 on
    // white is 1.54:1, 7A5A00 is 6.38:1).
    final accent = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;

    final baseHadiths = _showFavoritesOnly
        ? _allHadiths
              .where((h) => _favoriteHadiths.contains(h['title']))
              .toList()
        : List<Map<String, dynamic>>.from(_allHadiths);

    final displayedHadiths = _searchQuery.isEmpty
        ? baseHadiths
        : baseHadiths
              .where(
                (h) =>
                    ArabicSearchHelper.normalizeArabic(
                      h['title'] as String? ?? '',
                    ).contains(
                      ArabicSearchHelper.normalizeArabic(_searchQuery),
                    ) ||
                    ArabicSearchHelper.normalizeArabic(
                      h['hadith'] as String? ?? '',
                    ).contains(
                      ArabicSearchHelper.normalizeArabic(_searchQuery),
                    ),
              )
              .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _showFavoritesOnly ? 'المفضلة' : 'الأربعين النووية',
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
          ? ListView.builder(
              padding: EdgeInsets.all(10.w),
              itemCount: 8,
              itemBuilder: (_, __) => AppSkeleton.indexItem(),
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
                      hintText: 'ابحث في الأحاديث...',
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
                  child: displayedHadiths.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.bookmark_remove_outlined,
                                size: 60.w,
                                color: accent.withValues(alpha: 0.7),
                              ),
                              SizedBox(height: 10.h),
                              Text(
                                _showFavoritesOnly
                                    ? "لا توجد أحاديث مفضلة"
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
                          itemCount: displayedHadiths.length,
                          itemBuilder: (context, index) {
                            final hadith = displayedHadiths[index];
                            final isFav = _favoriteHadiths.contains(
                              hadith['title'],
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
                                                hadith['title'],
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
                                        hadith['title'],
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
                                          final String fullHadith =
                                              hadith['hadith'] as String? ?? '';
                                          if (fullHadith.isEmpty) {
                                            return const SizedBox.shrink();
                                          }
                                          final snippet =
                                              ArabicSearchHelper.getSnippet(
                                                fullHadith,
                                                _searchQuery,
                                                contextChars: 110,
                                              );
                                          return Padding(
                                            padding: EdgeInsets.only(top: 4.h),
                                            child: Text.rich(
                                              TextSpan(
                                                children:
                                                    ArabicSearchHelper.highlightMatch(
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
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                      baseStyle: TextStyle(
                                                        fontFamily:
                                                            AppConsts.cairo,
                                                        fontSize: 12.5.sp,
                                                        height: 1.4,
                                                        color: textColor
                                                            .withValues(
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
                                  child: Text(
                                    '${_allHadiths.indexOf(hadith) + 1}',
                                    style: const TextStyle(
                                      color: AppTokens.warmBlack,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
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
                                      _toggleFavorite(hadith['title']),
                                ),
                                onTap: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => NawawiDetailScreen(
                                        title: hadith['title'],
                                        hadithText: hadith['hadith'],
                                        description: hadith['description'],
                                        isFavorite: isFav,
                                        searchQuery: _searchQuery,
                                        onFavoriteToggle: () =>
                                            _toggleFavorite(hadith['title']),
                                      ),
                                    ),
                                  );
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

class NawawiDetailScreen extends StatefulWidget {
  final String title;
  final String hadithText;
  final String description;

  final bool isFavorite;
  final VoidCallback onFavoriteToggle;
  final String? searchQuery;

  const NawawiDetailScreen({
    super.key,
    required this.title,
    required this.hadithText,
    required this.description,
    required this.isFavorite,
    required this.onFavoriteToggle,
    this.searchQuery,
  });

  @override
  State<NawawiDetailScreen> createState() => _NawawiDetailScreenState();
}

class _NawawiDetailScreenState extends State<NawawiDetailScreen> {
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
    widget.onFavoriteToggle();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Readable gold: pale on dark, deep gold on light (E9CE85 on
    // white is 1.54:1, 7A5A00 is 6.38:1).
    final accent = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;
    final textColor = isDark ? AppTokens.white : AppTokens.cFF2D2D2D;
    final descBgColor = isDark ? AppTokens.black54 : AppTokens.grey50;
    final descTextColor = isDark ? AppTokens.grey300 : AppTokens.grey800;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          widget.title,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 16.sp,
            fontWeight: FontWeight.bold,
            color: AppTokens.warmBlack,
          ),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppTokens.warmBlack),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        actions: [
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
      body: SingleChildScrollView(
        padding: EdgeInsets.all(15.w),
        child: Column(
          children: [
            // Hadith Text Card
            GoldCard(
              borderRadius: BorderRadius.circular(20.r),
              child: Padding(
                padding: EdgeInsets.all(20.w),
                child: Column(
                  children: [
                    Text(
                      widget.hadithText,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: AppConsts.amiri,
                        fontSize: 20.sp,
                        height: 1.8,
                        color: textColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    SizedBox(height: 15.h),
                    // Copy Button
                    InkWell(
                      onTap: () {
                        Clipboard.setData(
                          ClipboardData(
                            text: "${widget.title}\n\n${widget.hadithText}",
                          ),
                        );
                        GoldToast.show(context, "تم نسخ الحديث");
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
                              "نسخ الحديث",
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                color: accent,
                                fontWeight: FontWeight.bold,
                                fontSize: 12.sp,
                              ),
                            ),
                            SizedBox(width: 5.w),
                            Icon(Icons.copy, size: 16.w, color: accent),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 20.h),

            // Description / Sharh
            if (widget.description.isNotEmpty)
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(15.w),
                decoration: BoxDecoration(
                  color: descBgColor,
                  borderRadius: BorderRadius.circular(15.r),
                  border: Border.all(
                    color:
                        (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight)
                            .withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      "شرح وفوائد",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 14.sp,
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                    ),
                    const Divider(color: AppTokens.goldBright, thickness: 0.5),
                    SizedBox(height: 5.h),
                    Text(
                      widget.description,
                      textAlign: TextAlign.justify,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 14.sp,
                        height: 1.6,
                        color: descTextColor,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
