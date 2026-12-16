import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_components.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_image_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_images.dart';
import 'package:ibad_al_rahmann/screens/fasting_days_screen.dart';
import 'package:ibad_al_rahmann/screens/more_screen.dart'
    show SalawatReminderDialog;
import 'package:ibad_al_rahmann/screens/muslim_azkar_screen.dart';
import 'package:ibad_al_rahmann/screens/occasions_screen.dart';
import 'package:ibad_al_rahmann/screens/tasbeeh_screen.dart';
import 'package:ibad_al_rahmann/screens/time_for_allah_screen.dart';

/// «عبادة» hub, opened from the home image tile.
///
/// Yousef approved this as a two-column grid of gold image tiles
/// (2026-12-17). المصحف الشخصي is deliberately absent here: it is an
/// entry inside the Mushaf (PageActionBar + min-layout flag button),
/// not a standalone worship-hub destination. Every destination and
/// behaviour below is otherwise unchanged.
class WorshipHubScreen extends StatelessWidget {
  const WorshipHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <_WorshipItem>[
      _WorshipItem(
        title: 'الأذكار',
        subtitle: 'أذكار الصباح والمساء وأذكار متنوعة',
        imagePath: AppImages.goldHubAzkar,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MuslimAzkarScreen()),
        ),
      ),
      _WorshipItem(
        title: 'السبحة',
        subtitle: 'عدّاد التسبيح والأذكار',
        // Existing app tasbih image, unchanged by Yousef's decision.
        imagePath: AppImages.existingTasbih,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const TasbeehScreen()),
        ),
      ),
      _WorshipItem(
        title: 'أيام الصيام',
        subtitle: 'تقويم أيام الصيام المستحبة',
        imagePath: AppImages.goldHubFasting,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const FastingDaysScreen()),
        ),
      ),
      _WorshipItem(
        title: 'وقت لله',
        subtitle: 'وقت مخصص للعبادة والذكر',
        imagePath: AppImages.goldHubTimeForAllah,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const TimeForAllahScreen()),
        ),
      ),
      _WorshipItem(
        title: 'المناسبات',
        subtitle: 'المناسبات والمواسم الإسلامية',
        imagePath: AppImages.goldHubOccasions,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const OccasionsScreen()),
        ),
      ),
      _WorshipItem(
        title: 'تنبيهات الصلاة على النبي',
        subtitle: 'تذكير دوري بالصلاة على النبي ﷺ',
        imagePath: AppImages.goldHubSalawat,
        onTap: () => showDialog(
          context: context,
          builder: (_) => const SalawatReminderDialog(),
        ),
      ),
    ];

    return Scaffold(
      backgroundColor: AppSurface.page(Theme.of(context)),
      appBar: const AppTopBar(title: 'عبادة'),
      body: SafeArea(
        child: GridView.builder(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.page,
            AppSpacing.page,
            AppSpacing.page,
            AppSpacing.page,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: AppSpacing.md,
            mainAxisSpacing: AppSpacing.md,
            childAspectRatio: appImageGridAspectRatio(context),
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return AppImageCard(
              key: ValueKey('worship-${item.title}'),
              imagePath: item.imagePath,
              title: item.title,
              subtitle: item.subtitle,
              onTap: item.onTap,
            );
          },
        ),
      ),
    );
  }
}

class _WorshipItem {
  final String title;
  final String subtitle;
  final String imagePath;
  final VoidCallback onTap;

  const _WorshipItem({
    required this.title,
    required this.subtitle,
    required this.imagePath,
    required this.onTap,
  });
}
