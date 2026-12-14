import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/theme/app_images.dart';
import 'package:ibad_al_rahmann/screens/fasting_days_screen.dart';
import 'package:ibad_al_rahmann/screens/more_screen.dart'
    show SalawatReminderDialog;
import 'package:ibad_al_rahmann/screens/mushaf_modes_screen.dart';
import 'package:ibad_al_rahmann/screens/muslim_azkar_screen.dart';
import 'package:ibad_al_rahmann/screens/occasions_screen.dart';
import 'package:ibad_al_rahmann/screens/tasbeeh_screen.dart';
import 'package:ibad_al_rahmann/screens/time_for_allah_screen.dart';

/// «عبادة» hub, opened from the home grid tile that replaced the
/// standalone السبحة tile. Gathers the worship entries that used to
/// live in المزيد (المصحف الشخصي، أيام الصيام، وقت لله، المناسبات،
/// تنبيهات الصلاة على النبي) together with الأذكار and السبحة, so
/// nothing became unreachable in the regrouping.
class WorshipHubScreen extends StatelessWidget {
  const WorshipHubScreen({super.key});

  // Gold role from the app theme. The light-mode variant is darkened so
  // gold text/icons keep >= 4.5:1 contrast on light surfaces; the
  // familiar #D0A871 already clears that on dark surfaces.
  static Color _gold(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? AppColors.primaryGold
      : AppColors.goldOnLight;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = <_WorshipItem>[
      _WorshipItem(
        title: 'الأذكار',
        subtitle: 'أذكار الصباح والمساء وأذكار متنوعة',
        leading: SvgPicture.asset(
          isDark ? AppImages.sectionsAzkarDark : AppImages.sectionsAzkarLight,
          width: 32.w,
          height: 32.w,
          fit: BoxFit.contain,
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MuslimAzkarScreen()),
        ),
      ),
      _WorshipItem(
        title: 'السبحة',
        subtitle: 'عدّاد التسبيح والأذكار',
        leading: Image.asset(
          'assets/images/pngtree-luxury-islamic-prayer-beads-macro-png-image_18712828.webp',
          width: 36.w,
          height: 36.w,
          fit: BoxFit.contain,
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const TasbeehScreen()),
        ),
      ),
      _WorshipItem(
        title: 'المصحف الشخصي',
        subtitle: 'تعليم الأخطاء — معلم / طالب / عام',
        leading: FaIcon(
          FontAwesomeIcons.bookQuran,
          color: _gold(context),
          size: 26.w,
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MushafModesScreen()),
        ),
      ),
      _WorshipItem(
        title: 'أيام الصيام',
        subtitle: 'تقويم أيام الصيام المستحبة',
        leading: Image.asset(
          'assets/images/fasting_days_icon.png',
          width: 36.w,
          height: 36.w,
          fit: BoxFit.contain,
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const FastingDaysScreen()),
        ),
      ),
      _WorshipItem(
        title: 'وقت لله',
        subtitle: 'وقت مخصص للعبادة والذكر',
        leading: Image.asset(
          'assets/images/time_for_allah_card.png',
          width: 36.w,
          height: 36.w,
          fit: BoxFit.contain,
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const TimeForAllahScreen()),
        ),
      ),
      _WorshipItem(
        title: 'المناسبات',
        subtitle: 'المناسبات والمواسم الإسلامية',
        leading: Image.asset(
          'assets/images/occasions_icon.png',
          width: 36.w,
          height: 36.w,
          fit: BoxFit.contain,
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const OccasionsScreen()),
        ),
      ),
      _WorshipItem(
        title: 'تنبيهات الصلاة على النبي',
        subtitle: 'تذكير دوري بالصلاة على النبي ﷺ',
        leading: Text(
          'ﷺ',
          style: TextStyle(fontSize: 26.sp, color: _gold(context), height: 1),
        ),
        onTap: () => showDialog(
          context: context,
          builder: (_) => const SalawatReminderDialog(),
        ),
      ),
    ];

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'عبادة',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: _gold(context),
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: _gold(context)),
      ),
      body: ListView.separated(
        padding: EdgeInsets.all(16.w),
        itemCount: items.length,
        separatorBuilder: (_, _) => SizedBox(height: 12.h),
        itemBuilder: (context, index) => _WorshipCard(item: items[index]),
      ),
    );
  }
}

class _WorshipCard extends StatelessWidget {
  final _WorshipItem item;

  const _WorshipCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = WorshipHubScreen._gold(context);
    // Directional chevron: points toward the trailing edge in both
    // RTL (left) and LTR (right) layouts.
    final chevron = Directionality.of(context) == TextDirection.rtl
        ? Icons.chevron_left_rounded
        : Icons.chevron_right_rounded;
    return Semantics(
      button: true,
      label: item.title,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16.r),
        child: InkWell(
          borderRadius: BorderRadius.circular(16.r),
          onTap: item.onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: 72.h),
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: 16.w,
              vertical: 12.h,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 48.w,
                  height: 48.w,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: isDark ? 0.16 : 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: item.leading,
                ),
                SizedBox(width: 16.w),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        item.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 13.sp,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Icon(
                  chevron,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 24.w,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorshipItem {
  final String title;
  final String subtitle;
  final Widget leading;
  final VoidCallback onTap;

  const _WorshipItem({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.onTap,
  });
}
