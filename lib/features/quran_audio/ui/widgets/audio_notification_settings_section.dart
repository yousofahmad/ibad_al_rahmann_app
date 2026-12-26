import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/app_constants.dart';
import '../../../../core/design/widgets/gold_card.dart';
import '../../../../core/helpers/extensions/theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/metallic_switch.dart';
import '../../logic/audio_notification_prefs.dart';

/// Settings for the Quran-audio playback notification. Only options
/// just_audio_background really supports are offered; action buttons
/// and the seek bar are system-derived and cannot be customised
/// (explained to the user at the bottom instead of faking toggles).
class AudioNotificationSettingsSection extends StatefulWidget {
  const AudioNotificationSettingsSection({super.key});

  @override
  State<AudioNotificationSettingsSection> createState() =>
      _AudioNotificationSettingsSectionState();
}

class _AudioNotificationSettingsSectionState
    extends State<AudioNotificationSettingsSection> {
  @override
  Widget build(BuildContext context) {
    final textColor = Theme.of(context).colorScheme.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          title: 'عنوان الإشعار',
          subtitle: 'يُطبق من السورة التالية',
          child: _choices(
            value: AudioNotificationPrefs.titleFormat,
            options: const {
              'surah': 'السورة أولًا',
              'reciter': 'القارئ أولًا',
              'combined': 'السورة والقارئ معًا',
            },
            onChanged: (v) async {
              await AudioNotificationPrefs.setTitleFormat(v);
              if (mounted) setState(() {});
            },
          ),
        ),
        _card(
          title: 'صورة الإشعار',
          subtitle: 'إظهار الصورة الذهبية بجانب العنوان (من السورة التالية)',
          trailing: MetallicSwitch(
            value: AudioNotificationPrefs.showArtwork,
            onChanged: (v) async {
              await AudioNotificationPrefs.setShowArtwork(v);
              if (mounted) setState(() {});
            },
          ),
        ),
        _card(
          title: 'أيقونة شريط الحالة',
          subtitle: 'تُطبق بعد إعادة تشغيل التطبيق',
          child: _choices(
            value: AudioNotificationPrefs.icon,
            options: const {
              'audio': 'الصوتيات',
              'wird': 'الورد',
              'general': 'العامة',
            },
            onChanged: (v) async {
              await AudioNotificationPrefs.setIcon(v);
              if (mounted) setState(() {});
            },
          ),
        ),
        _card(
          title: 'يبقى الإشعار عند الإيقاف المؤقت',
          subtitle: 'بدونها يمكن مسح الإشعار أثناء الإيقاف (بعد إعادة التشغيل)',
          trailing: MetallicSwitch(
            value: AudioNotificationPrefs.keepWhilePaused,
            onChanged: (v) async {
              await AudioNotificationPrefs.setKeepWhilePaused(v);
              if (mounted) setState(() {});
            },
          ),
        ),
        _card(
          title: 'لون الإشعار',
          subtitle: 'يُطبق بعد إعادة تشغيل التطبيق',
          child: _choices(
            value: AudioNotificationPrefs.colorName,
            options: const {
              'gold': 'ذهبي',
              'brightGold': 'ذهبي فاتح',
              'black': 'أسود',
            },
            onChanged: (v) async {
              await AudioNotificationPrefs.setColorName(v);
              if (mounted) setState(() {});
            },
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 8.h),
          child: Text(
            'ملحوظة: أزرار التشغيل والإيقاف وشريط التقديم في الإشعار '
            'يحددها نظام أندرويد نفسه ولا يمكن تغييرها أو إخفاؤها من '
            'داخل التطبيق.',
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontSize: 13.sp,
              color: textColor.withValues(alpha: 0.7),
              height: 1.6,
            ),
          ),
        ),
      ],
    );
  }

  Widget _card({
    required String title,
    required String subtitle,
    Widget? child,
    Widget? trailing,
  }) {
    final textColor = Theme.of(context).colorScheme.onSurface;
    return GoldCard(
      margin: EdgeInsets.only(bottom: 12.h),
      borderRadius: BorderRadius.circular(16.r),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 12.sp,
                        color: textColor.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          if (child != null) ...[SizedBox(height: 12.h), child],
        ],
      ),
    );
  }

  Widget _choices({
    required String value,
    required Map<String, String> options,
    required ValueChanged<String> onChanged,
  }) {
    return Wrap(
      spacing: 8.w,
      runSpacing: 8.h,
      children: [
        for (final entry in options.entries)
          _choiceChip(
            label: entry.value,
            selected: entry.key == value,
            onTap: () => onChanged(entry.key),
          ),
      ],
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
        decoration: BoxDecoration(
          gradient: selected
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppTokens.goldMetal1,
                    AppTokens.goldPale,
                    AppTokens.goldDeep,
                    AppTokens.goldPale,
                    AppTokens.goldMetal2,
                  ],
                )
              : null,
          color: selected ? null : AppTokens.transparent,
          borderRadius: BorderRadius.circular(999.r),
          border: Border.all(color: AppTokens.goldFrame, width: 1.2),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppConsts.cairo,
            fontSize: 13.sp,
            fontWeight: FontWeight.bold,
            color: selected ? AppTokens.inkOnGold : context.goldText,
          ),
        ),
      ),
    );
  }
}
