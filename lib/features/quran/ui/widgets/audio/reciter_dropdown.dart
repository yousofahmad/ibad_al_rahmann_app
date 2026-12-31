import 'package:flutter/material.dart';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/screen_details.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';

class ReciterDropdown extends StatelessWidget {
  final VersePlayerCubit cubit;

  /// Full-width centred metallic field (unlock-ayah settings), instead
  /// of the compact chip used inside the verse player. The compact
  /// chip sizes to the name and hugs the start edge, which looked
  /// broken as the only control in a settings card (Yousef,
  /// 2026-12-31: «اسم القارئ مستفز شكلها كده»).
  final bool expanded;

  const ReciterDropdown({
    super.key,
    required this.cubit,
    this.expanded = false,
  });

  @visibleForTesting
  static List<ReciterAudioModel> filterReciters({
    required Iterable<ReciterAudioModel> reciters,
    bool? wordByWord,
    ReciterAudioMode? mode,
    String? category,
    String searchQuery = '',
  }) {
    final query = searchQuery.trim().toLowerCase();
    final selectedMode =
        mode ??
        (wordByWord == true
            ? ReciterAudioMode.wordByWord
            : ReciterAudioMode.ayahByAyah);
    return reciters.where((r) {
      if (!r.supportsMode(selectedMode)) return false;
      if (category != null && category != 'الكل' && r.category != category) {
        return false;
      }
      if (query.isEmpty) return true;
      return r.displayName.toLowerCase().contains(query) ||
          r.name.toLowerCase().contains(query) ||
          r.style.toLowerCase().contains(query) ||
          r.category.toLowerCase().contains(query);
    }).toList();
  }

  static void showReciterSelectionModal(
    BuildContext context,
    VersePlayerCubit cubit,
  ) {
    final activeModel =
        cubit.currentReciterModel ??
        ReciterAudioHelper.getReciterById(cubit.reciter ?? 'mishari_alafasy');
    String searchQuery = '';
    String? selectedCategory;
    var selectedMode = cubit.isHighlightWordByWord
        ? ReciterAudioMode.wordByWord
        : ReciterAudioMode.ayahByAyah;

    final categories = [
      'الكل',
      'عمالقة القراء (مصر)',
      'أئمة الحرمين الشريفين',
      'مشاهير القراء',
      'المصحف المعلم',
      'قراءات وروايات',
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return ValueListenableBuilder<List<ReciterAudioModel>>(
              valueListenable: ReciterAudioHelper.availableRecitersNotifier,
              builder: (context, allReciters, _) {
                final isDark = Theme.of(context).brightness == Brightness.dark;
                final sheetBg = QuranColors.paperSurface(
                  isDark ? QuranColors.paperBlack : QuranColors.paperCream,
                );
                final textColor = isDark ? Colors.white : Colors.black87;
                final gold = isDark
                    ? QuranColors.mushafGoldOnDark
                    : QuranColors.mushafGoldOnLight;

                final filteredReciters = ReciterDropdown.filterReciters(
                  reciters: allReciters,
                  mode: selectedMode,
                  category: selectedCategory,
                  searchQuery: searchQuery,
                );

                return Container(
                  height: context.screenHeight * 0.82,
                  decoration: BoxDecoration(
                    color: sheetBg,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(24.r),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      // Handle bar
                      Container(
                        margin: EdgeInsets.only(top: 12.h, bottom: 8.h),
                        width: 40.w,
                        height: 4.h,
                        decoration: BoxDecoration(
                          color: gold.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(2.r),
                        ),
                      ),

                      // Header
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 20.w,
                          vertical: 6.h,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.record_voice_over_rounded,
                              color: gold,
                              size: 24.sp,
                            ),
                            SizedBox(width: 10.w),
                            Expanded(
                              child: Text(
                                'اختيار القارئ ونمط التظليل',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppConsts.expoArabic,
                                  fontSize: 16.5.sp,
                                  fontWeight: FontWeight.bold,
                                  color: gold,
                                ),
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: () => Navigator.pop(modalCtx),
                              icon: Icon(
                                Icons.close_rounded,
                                color: textColor.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Mode Toggle Bar (Word by Word vs Verse Only)
                      Container(
                        margin: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 6.h,
                        ),
                        padding: EdgeInsets.all(4.w),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.black.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(16.r),
                          border: Border.all(
                            color: gold.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () {
                                  selectedMode = ReciterAudioMode.wordByWord;
                                  setModalState(() {});
                                },
                                borderRadius: BorderRadius.circular(12.r),
                                child: Container(
                                  padding: EdgeInsets.symmetric(vertical: 8.h),
                                  decoration: BoxDecoration(
                                    color:
                                        selectedMode ==
                                            ReciterAudioMode.wordByWord
                                        ? gold
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12.r),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.spellcheck_rounded,
                                        size: 16.sp,
                                        color:
                                            selectedMode ==
                                                ReciterAudioMode.wordByWord
                                            ? Colors.white
                                            : textColor.withValues(alpha: 0.6),
                                      ),
                                      SizedBox(width: 6.w),
                                      Flexible(
                                        child: Text(
                                          'مقسم كلمات (تظليل كلمة)',
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: AppConsts.expoArabic,
                                            fontSize: 12.sp,
                                            fontWeight: FontWeight.bold,
                                            color:
                                                selectedMode ==
                                                    ReciterAudioMode.wordByWord
                                                ? Colors.white
                                                : textColor.withValues(
                                                    alpha: 0.7,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: () {
                                  selectedMode = ReciterAudioMode.ayahByAyah;
                                  setModalState(() {});
                                },
                                borderRadius: BorderRadius.circular(12.r),
                                child: Container(
                                  padding: EdgeInsets.symmetric(vertical: 8.h),
                                  decoration: BoxDecoration(
                                    color:
                                        selectedMode ==
                                            ReciterAudioMode.ayahByAyah
                                        ? gold
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12.r),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.auto_stories_rounded,
                                        size: 16.sp,
                                        color:
                                            selectedMode ==
                                                ReciterAudioMode.ayahByAyah
                                            ? Colors.white
                                            : textColor.withValues(alpha: 0.6),
                                      ),
                                      SizedBox(width: 6.w),
                                      Flexible(
                                        child: Text(
                                          'مقسم آيات (تظليل آية)',
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: AppConsts.expoArabic,
                                            fontSize: 12.sp,
                                            fontWeight: FontWeight.bold,
                                            color:
                                                selectedMode ==
                                                    ReciterAudioMode.ayahByAyah
                                                ? Colors.white
                                                : textColor.withValues(
                                                    alpha: 0.7,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Search Bar
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 4.h,
                        ),
                        child: TextField(
                          onChanged: (val) {
                            setModalState(() {
                              searchQuery = val;
                            });
                          },
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontSize: 13.5.sp,
                            color: textColor,
                          ),
                          decoration: InputDecoration(
                            hintText: 'ابحث عن اسم القارئ...',
                            hintStyle: TextStyle(
                              fontFamily: AppConsts.expoArabic,
                              fontSize: 13.sp,
                              color: textColor.withValues(alpha: 0.45),
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              color: gold,
                              size: 20.sp,
                            ),
                            filled: true,
                            fillColor: isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.black.withValues(alpha: 0.04),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 16.w,
                              vertical: 10.h,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14.r),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),

                      // Category Pills
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 6.h,
                        ),
                        child: Row(
                          children: categories.map((cat) {
                            final isCatSelected =
                                (selectedCategory == cat) ||
                                (selectedCategory == null && cat == 'الكل');
                            return Padding(
                              padding: EdgeInsets.only(left: 8.w),
                              child: InkWell(
                                onTap: () {
                                  setModalState(() {
                                    selectedCategory = cat == 'الكل'
                                        ? null
                                        : cat;
                                  });
                                },
                                borderRadius: BorderRadius.circular(12.r),
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 10.w,
                                    vertical: 5.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isCatSelected
                                        ? gold
                                        : (isDark
                                              ? Colors.white10
                                              : Colors.black.withValues(
                                                  alpha: 0.04,
                                                )),
                                    borderRadius: BorderRadius.circular(12.r),
                                  ),
                                  child: Text(
                                    cat,
                                    style: TextStyle(
                                      fontFamily: AppConsts.cairo,
                                      fontSize: 11.sp,
                                      fontWeight: FontWeight.bold,
                                      color: isCatSelected
                                          ? Colors.white
                                          : textColor.withValues(alpha: 0.75),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),

                      SizedBox(height: 4.h),

                      // Reciters List
                      Expanded(
                        child: ListView.separated(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16.w,
                            vertical: 6.h,
                          ),
                          itemCount: filteredReciters.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: textColor.withValues(alpha: 0.08),
                          ),
                          itemBuilder: (context, index) {
                            final reciterItem = filteredReciters[index];
                            final isSelected = reciterItem.id == activeModel.id;
                            return InkWell(
                              onTap: () {
                                cubit.selectReciter(
                                  reciterItem,
                                  mode: selectedMode,
                                );
                                Navigator.pop(modalCtx);
                              },
                              borderRadius: BorderRadius.circular(14.r),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14.w,
                                  vertical: 10.h,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? gold.withValues(alpha: 0.12)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14.r),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38.w,
                                      height: 38.w,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isSelected
                                            ? gold
                                            : gold.withValues(alpha: 0.15),
                                      ),
                                      child: Icon(
                                        isSelected
                                            ? Icons.check_rounded
                                            : Icons.headphones_rounded,
                                        color: isSelected ? Colors.white : gold,
                                        size: 18.sp,
                                      ),
                                    ),
                                    SizedBox(width: 12.w),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            reciterItem.displayName,
                                            style: TextStyle(
                                              fontFamily: AppConsts.expoArabic,
                                              fontSize: 14.sp,
                                              fontWeight: isSelected
                                                  ? FontWeight.bold
                                                  : FontWeight.w600,
                                              color: isSelected
                                                  ? gold
                                                  : textColor,
                                            ),
                                          ),
                                          SizedBox(height: 3.h),
                                          Wrap(
                                            spacing: 6.w,
                                            runSpacing: 4.h,
                                            children: [
                                              Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 6.w,
                                                  vertical: 1.5.h,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: (isDark
                                                      ? Colors.white12
                                                      : Colors.black12),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        4.r,
                                                      ),
                                                ),
                                                child: Text(
                                                  reciterItem.style,
                                                  style: TextStyle(
                                                    fontFamily: AppConsts.cairo,
                                                    fontSize: 9.5.sp,
                                                    fontWeight: FontWeight.bold,
                                                    color: textColor.withValues(
                                                      alpha: 0.7,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isSelected)
                                      Container(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 8.w,
                                          vertical: 3.h,
                                        ),
                                        decoration: BoxDecoration(
                                          color: gold,
                                          borderRadius: BorderRadius.circular(
                                            8.r,
                                          ),
                                        ),
                                        child: Text(
                                          'المحدد',
                                          style: TextStyle(
                                            fontFamily: AppConsts.expoArabic,
                                            fontSize: 10.sp,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeModel =
        cubit.currentReciterModel ??
        ReciterAudioHelper.getReciterById(cubit.reciter ?? 'mishari_alafasy');

    if (expanded) {
      return InkWell(
        onTap: () => showReciterSelectionModal(context, cubit),
        borderRadius: BorderRadius.circular(16.r),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: MetallicGold.stops,
            ),
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: MetallicGold.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.record_voice_over_rounded,
                color: MetallicGold.onGold,
                size: 20.sp,
              ),
              SizedBox(width: 8.w),
              Flexible(
                child: Text(
                  activeModel.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: MetallicGold.onGold,
                  ),
                ),
              ),
              SizedBox(width: 8.w),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: MetallicGold.onGold,
                size: 22.sp,
              ),
            ],
          ),
        ),
      );
    }

    // Compact chip in the same metallic gold as the expanded field
    // and the app buttons — the old translucent Mushaf gold read
    // pale/beige against the unified theme (Yousef, 2026-12-31).
    return InkWell(
      onTap: () => showReciterSelectionModal(context, cubit),
      borderRadius: BorderRadius.circular(20.r),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: MetallicGold.stops,
          ),
          borderRadius: BorderRadius.circular(20.r),
          border: Border.all(color: MetallicGold.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.record_voice_over_rounded,
              color: MetallicGold.onGold,
              size: 14.sp,
            ),
            SizedBox(width: 4.w),
            Flexible(
              child: Text(
                activeModel.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 11.sp,
                  fontWeight: FontWeight.bold,
                  color: MetallicGold.onGold,
                ),
              ),
            ),
            SizedBox(width: 2.w),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: MetallicGold.onGold,
              size: 15.sp,
            ),
          ],
        ),
      ),
    );
  }
}
