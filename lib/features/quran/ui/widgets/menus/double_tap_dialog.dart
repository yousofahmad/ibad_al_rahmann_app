import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/app_constants.dart';

import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/mushaf_widgets.dart';

class DoubleTapDialog extends StatelessWidget {
  const DoubleTapDialog({super.key, this.paperColor});

  /// Current Mushaf paper colour (captured before opening, when known).
  final Color? paperColor;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).primaryColor;
    final paper = paperColor ?? mushafPaperColorOf(context);
    final textColor = QuranColors.onPaper(paper);
    final subTextColor = textColor.withValues(alpha: 0.75);
    final accent = QuranColors.adjustedForText(
      primaryColor,
      QuranColors.paperSurface(paper),
    );

    return AlertDialog(
      backgroundColor: QuranColors.paperSurface(paper),
      surfaceTintColor: Colors.transparent,
      contentPadding: EdgeInsets.fromLTRB(20.w, 15.h, 20.w, 10.h),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Column(
        children: [
          Icon(Icons.tips_and_updates_outlined, color: accent, size: 30),
          SizedBox(height: 10.h),
          Text(
            'تلميحات التصفح',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: textColor,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHintRow(
              Icons.fullscreen_rounded,
              'ضغطتين',
              'التبديل بين الوضع المصغر (التحكمات ظاهرة فوق وتحت) والوضع المكبر (الصفحة كاملة) — وضغطتين تاني ترجعك للوضع اللي كنت فيه',
              textColor,
              subTextColor,
              accent,
            ),
            SizedBox(height: 15.h),
            _buildHintRow(
              Icons.zoom_in_rounded,
              'تكبير الصفحة',
              'استخدم أصبعين (القرص) لتكبير وتصغير الصفحة يدوياً',
              textColor,
              subTextColor,
              accent,
            ),
            SizedBox(height: 15.h),
            _buildHintRow(
              Icons.touch_app_outlined,
              'ضغطة مطولة',
              'التفسير والمشاركة ومشغل الآيات لكل آية',
              textColor,
              subTextColor,
              accent,
            ),
            SizedBox(height: 15.h),
            _buildHintRow(
              Icons.touch_app,
              'ضغطة واحدة',
              'إظهار/إخفاء التحكمات وقائمة الخيارات (المحفوظات، الألوان، البحث، الأوتو سكرول)',
              textColor,
              subTextColor,
              accent,
            ),
            SizedBox(height: 15.h),
            _buildHintRow(
              Icons.auto_stories_outlined,
              'تنسيقات المصحف',
              'افتح أي تنسيق لقراءة وصفه ومعرفة الفرق قبل التنزيل أو التفعيل.',
              textColor,
              subTextColor,
              accent,
            ),
          ],
        ),
      ),
      actions: [
        Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: MushafPrimaryButton(
              label: 'فهمت ذلك',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHintRow(
    IconData icon,
    String title,
    String desc,
    Color textColor,
    Color subTextColor,
    Color accent,
  ) {
    return Row(
      textDirection: TextDirection.rtl,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: accent, size: 20),
        ),
        SizedBox(width: 12.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: textColor,
                ),
                textDirection: TextDirection.rtl,
              ),
              Text(
                desc,
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontSize: 12,
                  color: subTextColor,
                ),
                textDirection: TextDirection.rtl,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
