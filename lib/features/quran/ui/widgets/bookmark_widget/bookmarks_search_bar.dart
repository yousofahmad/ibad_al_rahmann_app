import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/mushaf_widgets.dart';

class BookmarksSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onClear;

  const BookmarksSearchBar({
    super.key,
    required this.controller,
    required this.onClear,
    this.paperColor,
  });

  /// Current Mushaf paper colour; falls back to the cubit when null.
  final Color? paperColor;

  @override
  Widget build(BuildContext context) {
    final paper = paperColor ?? mushafPaperColorOf(context);
    final bgColor = QuranColors.paperCard(paper);
    final borderColor = Theme.of(context).primaryColor.withValues(alpha: 0.28);
    final onPaper = QuranColors.onPaper(paper);
    final hintColor = onPaper.withValues(alpha: 0.5);
    final iconColor = onPaper.withValues(alpha: 0.5);
    final textColor = onPaper;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(25.r),
        border: Border.all(color: borderColor),
      ),
      child: TextField(
        controller: controller,
        style: TextStyle(fontSize: 14.sp, color: textColor),
        decoration: InputDecoration(
          hintText: 'ابحث في المحفوظات...',
          hintStyle: TextStyle(fontSize: 14.sp, color: hintColor),
          prefixIcon: Icon(Icons.search, size: 20.w, color: iconColor),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, child) {
              return value.text.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        controller.clear();
                        onClear();
                      },
                      icon: Icon(Icons.clear, size: 20.w, color: iconColor),
                    )
                  : const SizedBox.shrink();
            },
          ),
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(vertical: 12.h),
        ),
      ),
    );
  }
}
