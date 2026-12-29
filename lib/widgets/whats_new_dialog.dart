import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:ibad_al_rahmann/core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/screens/app_features_guide_screen.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

class WhatsNewDialog extends StatelessWidget {
  const WhatsNewDialog({super.key, this.version = _contentVersion});

  final String version;

  static const String _versionKey = 'last_seen_whats_new_version';

  /// Content version of the notes below; used only as a fallback if
  /// the platform version cannot be read. The gate itself compares
  /// against the *installed* version so the dialog appears on first
  /// install and on the first open of every new version, not only
  /// from About (Yousef 2026-12-25).
  static const String _contentVersion = '1.2.0';

  static bool _showing = false;

  static Future<String> _installedVersion() async {
    try {
      final info = await PackageInfo.fromPlatform().timeout(
        const Duration(milliseconds: 300),
      );
      return info.version.isEmpty ? _contentVersion : info.version;
    } catch (_) {
      return _contentVersion;
    }
  }

  static Future<void> checkAndShow(BuildContext context) async {
    if (_showing) {
      AppLogger.logEvent('WhatsNew', 'show_skipped', {
        'reason': 'already_showing',
      });
      return;
    }
    final prefs = CacheHelper.prefs;
    final version = await _installedVersion();
    // null (first install) and any older version both show.
    final lastSeen = prefs.getString(_versionKey);
    if (lastSeen == version) {
      AppLogger.logEvent('WhatsNew', 'show_skipped', {
        'reason': 'already_seen_current_version',
        'installedVersion': version,
        'lastSeenVersion': lastSeen,
      });
      return;
    }
    AppLogger.logEvent('WhatsNew', 'show_decided', {
      'reason': lastSeen == null ? 'first_install' : 'new_version',
      'installedVersion': version,
      'lastSeenVersion': lastSeen ?? 'none',
    });
    _showing = true;
    try {
      // Wait until the app is actually foregrounded (permission sheet /
      // splash handover can leave lifecycle != resumed at first frame);
      // give up after ~15s rather than presenting into a dead route.
      for (var i = 0; i < 50; i++) {
        if (!context.mounted) return;
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
          break;
        }
        await Future.delayed(const Duration(milliseconds: 300));
      }
      await Future.delayed(const Duration(milliseconds: 800));
      if (!context.mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => WhatsNewDialog(version: version),
      );
      // Mark seen only after the user actually saw and dismissed it.
      await prefs.setString(_versionKey, version);
      AppLogger.logEvent('WhatsNew', 'shown_and_dismissed', {
        'installedVersion': version,
      });
    } finally {
      _showing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = AppSurface.border(scheme);

    return Dialog(
      backgroundColor: AppSurface.card(scheme),
      surfaceTintColor: AppTokens.transparent,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.page,
        vertical: AppSpacing.section,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.sheet),
        side: border,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _WhatsNewHeader(scheme: scheme, version: version),
            Divider(height: 1, thickness: 1, color: border.color),
            Flexible(
              flex: 3,
              child: ListView.builder(
                key: const ValueKey('whats_new_scroll_view'),
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AppSpacing.page,
                  AppSpacing.page,
                  AppSpacing.page,
                  AppSpacing.sm,
                ),
                itemCount: _groups.length,
                itemBuilder: (context, index) {
                  return _WhatsNewGroupSection(
                    group: _groups[index],
                    isLast: index == _groups.length - 1,
                  );
                },
              ),
            ),
            Divider(height: 1, thickness: 1, color: border.color),
            // Loose + scrollable so large text scales shrink/scroll the
            // actions instead of overflowing the dialog (320dp at 2x).
            Flexible(
              flex: 2,
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsetsDirectional.all(AppSpacing.page),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MetallicOutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          AppSizes.touchTarget,
                        ),
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: AppSpacing.page,
                          vertical: AppSpacing.sm,
                        ),
                        foregroundColor: MetallicGold.frameTextLight,
                        side: const BorderSide(color: MetallicGold.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.stadium,
                        ),
                      ),
                      icon: const Icon(
                        Icons.explore_rounded,
                        size: AppSizes.iconSmall,
                      ),
                      label: Text(
                        'استكشف دليل مميزات التطبيق الشامل',
                        textAlign: TextAlign.center,
                        style: AppText.labelLarge(
                          Theme.of(context).brightness == Brightness.dark
                              ? MetallicGold.brightGold
                              : MetallicGold.frameTextLight,
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AppFeaturesGuideScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    MetallicButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          AppSizes.touchTarget,
                        ),
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: AppSpacing.page,
                          vertical: AppSpacing.sm,
                        ),
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.stadium,
                        ),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'متابعة واستخدام التطبيق',
                        textAlign: TextAlign.center,
                        style: AppText.labelLarge(MetallicGold.onGold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhatsNewHeader extends StatelessWidget {
  const _WhatsNewHeader({required this.scheme, required this.version});

  final ColorScheme scheme;
  final String version;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.all(AppSpacing.page),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: AppSizes.touchTarget,
            height: AppSizes.touchTarget,
            decoration: BoxDecoration(
              color: AppSurface.tonal(scheme),
              shape: BoxShape.circle,
              border: Border.fromBorderSide(AppSurface.border(scheme)),
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: scheme.onPrimaryContainer,
              size: AppSizes.icon,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'ما الجديد في هذا التحديث',
                    style: AppText.titleLarge(
                      Theme.of(context).brightness == Brightness.dark
                          ? MetallicGold.brightGold
                          : MetallicGold.frameTextLight,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'الإصدار $version',
                  style: AppText.bodySmall(scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WhatsNewGroupSection extends StatelessWidget {
  const _WhatsNewGroupSection({required this.group, required this.isLast});

  final _WhatsNewGroup group;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsetsDirectional.only(
        bottom: isLast ? AppSpacing.sm : AppSpacing.section,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  group.icon,
                  color: scheme.primary,
                  size: AppSizes.iconSmall,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    group.title,
                    style: AppText.titleMedium(scheme.primary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final entry in group.entries) _WhatsNewEntryTile(entry: entry),
        ],
      ),
    );
  }
}

class _WhatsNewEntryTile extends StatelessWidget {
  const _WhatsNewEntryTile({required this.entry});

  final _WhatsNewEntry entry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: AppSizes.leadingSlot,
            height: AppSizes.leadingSlot,
            decoration: BoxDecoration(
              color: AppSurface.tonal(scheme),
              shape: BoxShape.circle,
              border: Border.fromBorderSide(AppSurface.border(scheme)),
            ),
            child: Icon(
              entry.icon,
              color: scheme.onPrimaryContainer,
              size: AppSizes.iconSmall,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.title, style: AppText.titleSmall(scheme.onSurface)),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  entry.description,
                  style: AppText.bodyMedium(scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WhatsNewGroup {
  const _WhatsNewGroup({
    required this.title,
    required this.icon,
    required this.entries,
  });

  final String title;
  final IconData icon;
  final List<_WhatsNewEntry> entries;
}

class _WhatsNewEntry {
  const _WhatsNewEntry({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}

const List<_WhatsNewGroup> _groups = [
  _WhatsNewGroup(
    title: 'المصحف والورد وآية عند فتح القفل',
    icon: Icons.menu_book_rounded,
    entries: [
      _WhatsNewEntry(
        icon: Icons.pie_chart_rounded,
        title: 'توزيع أوراد الختمة على الصلوات',
        description:
            'أصبح بإمكانك توزيع وردك اليومي للختمة على الصلوات الخمس ليتم احتسابه بشكل جزئي مع كل صلاة، حتى لو اخترت وضع "بدون تذكير".',
      ),
      _WhatsNewEntry(
        icon: Icons.play_circle_fill_rounded,
        title: 'تشغيل الصوتيات في الخلفية',
        description:
            'استمرار تشغيل التلاوات القرآنية في المكتبة الصوتية أثناء إغلاق الشاشة أو تصفح التطبيقات الأخرى، مع إضافة زر لإيقاف التشغيل وإخفاء المشغل بسهولة.',
      ),
      _WhatsNewEntry(
        icon: Icons.audiotrack_rounded,
        title: 'المكتبة الصوتية الشاملة الموحدة (112 قارئاً) وتظليل الكلمات',
        description:
            'توحيد قاعدة بيانات القراء كاملة (112 قارئاً) في جميع شاشات التطبيق والمصحف، مع دعم وضع القراءة كلمة بكلمة والتظليل المتزامن الذهبي والتشغيل المباشر بسلاسة تامة.',
      ),
      _WhatsNewEntry(
        icon: Icons.auto_stories_rounded,
        title: 'دعاء ختم القرآن المأثور (كتاب الأذكار للنووي) وبطاقات المشاركة',
        description:
            'اعتماد نص دعاء ختم القرآن المأثور والمستحب من كتاب الأذكار للإمام النووي، مع إمكانية مشاركته أو حفظه كصورة إسلامية فاخرة بثيمات متعددة عالية الدقة.',
      ),
      _WhatsNewEntry(
        icon: Icons.menu_book_rounded,
        title: 'استعادة العرض الكامل لصفحة المصحف في الورد',
        description:
            'عرض صفحات المصحف الشريف في قارئ الورد القرآني بـ 15 سطراً أصيلاً وأبعاد مطابقة تماماً للمصحف العادي مع تجربة قراءة خاشعة وغامرة.',
      ),
      _WhatsNewEntry(
        icon: Icons.fact_check_rounded,
        title: 'المصحف الشخصي وتعليم الأخطاء',
        description:
            'علّم أخطاء الحفظ والتسميع بأنواعها، مع أوضاع المعلم والطالب والعام، ودعم أكثر من طالب، وتعليم الحرف أو التشكيل نفسه.',
      ),
      _WhatsNewEntry(
        icon: Icons.lock_open_rounded,
        title: 'آية عند فتح القفل',
        description:
            'تظهر آية من وردك عند فتح الشاشة، مع تشغيلها، وتسجيلها فورًا عند الضغط على ✓، واختيار وقت الظهور والتفسير، واتباع نافذة الآية لثيم التطبيق.',
      ),
      _WhatsNewEntry(
        icon: Icons.record_voice_over_rounded,
        title: 'صوت الكلمة وتنزيل المصحف كاملًا',
        description:
            'استمع إلى الكلمة داخل الآية عند توفر توقيتها، ونزّل تلاوة قارئ كاملة بعد معرفة حجم التنزيل وتأكيده.',
      ),
      _WhatsNewEntry(
        icon: Icons.signpost_rounded,
        title: 'إصلاح التنقل داخل المصحف',
        description:
            'إصلاح القفز من الفهرس إلى الصفحة، والانتقال إلى موضع الخطأ، والتبديل بين العرض المصغر والكامل دون رجوع الصفحة أو تعليق التطبيق.',
      ),
      _WhatsNewEntry(
        icon: Icons.movie_creation_rounded,
        title: 'منشئ فيديو القرآن',
        description: 'أنشئ مقاطع قرآنية قابلة للمشاركة من داخل التطبيق.',
      ),
    ],
  ),
  _WhatsNewGroup(
    title: 'صلاتي والإشعارات',
    icon: Icons.notifications_active_rounded,
    entries: [
      _WhatsNewEntry(
        icon: Icons.volume_off_rounded,
        title: 'وضع الهاتف على الصامت تلقائيًا حول الصلاة',
        description:
            'اختر المدة قبل الأذان وبعده لتحويل رنين الهاتف الفعلي إلى الصامت ثم استعادة وضع الرنين السابق. لا يفعّل وضع عدم الإزعاج ولا يغيّر مستوى صوت المنبهات.',
      ),
      _WhatsNewEntry(
        icon: Icons.volume_up_rounded,
        title: 'تنبيهات الصلاة على النبي مع ساعات الهدوء',
        description:
            'أصبحت تنبيهات الصلاة على النبي (الدورية وعند فتح الشاشة) تلتزم تماماً بساعات الهدوء المخصصة لها، مع إمكانية اختيار أصوات مخصصة وإصلاح عملها بدقة.',
      ),
      _WhatsNewEntry(
        icon: Icons.notifications_off_rounded,
        title: 'تنظيف إشعارات الصلاة',
        description:
            'عند إغلاق إشعار الأذان من شاشة التنبيه (Prayer Focus)، سيتم تلقائياً مسح أي إشعارات مجمّعة فارغة للصلوات للحفاظ على شريط الإشعارات نظيفاً.',
      ),
      _WhatsNewEntry(
        icon: Icons.nightlight_round,
        title: 'معالجة توقيت العشاء المتأخر بعد منتصف الليل',
        description:
            'توحيد تسجيل صلاة العشاء المتأخرة بعد منتصف الليل وحتى أذان الفجر لتُحتسب دائماً ضمن اليوم النشط الفعلي الصحيح.',
      ),
      _WhatsNewEntry(
        icon: Icons.text_fields_rounded,
        title: 'نصوص صلاة متجددة',
        description:
            'تتغير نصوص إشعارات الصلوات من يوم لآخر، مع تنبيه الضحى افتراضيًا بعد الشروق بعشرين دقيقة.',
      ),
      _WhatsNewEntry(
        icon: Icons.timer_rounded,
        title: 'شريط الصلاة أوضح',
        description:
            'يعرض الشريط «متبقي على» قبل الصلاة و«مضى على» بعدها، مع عدّاد واضح في المنتصف لا ينقطع.',
      ),
      _WhatsNewEntry(
        icon: Icons.shield_rounded,
        title: 'نافذة صلاتي أكثر ثباتًا',
        description:
            'تتبع النافذة ثيم التطبيق، وتعود إذا أغلقها النظام قبل أن تختار «صلّيت» أو التأجيل، ويعمل التأجيل بعد خمس دقائق دون إيقاظ الشاشة.',
      ),
      _WhatsNewEntry(
        icon: Icons.wb_sunny_rounded,
        title: 'حماية إضافية لتنبيه الفجر',
        description:
            'فحوصات قبل الفجر وبعده تساعد على عدم ضياع الأذان أو نافذة صلاتي.',
      ),
      _WhatsNewEntry(
        icon: Icons.alarm_add_rounded,
        title: 'تذكيرات مخصصة وتكبيرات قابلة للضبط',
        description:
            'أنشئ تذكيراتك اليومية، واضبط مدة التكبيرات المطلقة والمقيدة ومواعيدها.',
      ),
      _WhatsNewEntry(
        icon: Icons.campaign_rounded,
        title: 'إعلانات مهمة داخل التطبيق',
        description: 'يمكن أن تصلك التنبيهات المهمة العامة مباشرة عند الحاجة.',
      ),
    ],
  ),
  _WhatsNewGroup(
    title: 'الأذكار والعبادة',
    icon: Icons.mosque_rounded,
    entries: [
      _WhatsNewEntry(
        icon: Icons.text_fields_rounded,
        title: 'تحسين بطاقة الصلاة على النبي',
        description:
            'أصبحت عبارة «الصلاة على النبي صلى الله عليه وسلم» في سطر واحد مع احتواء النص داخل إطار البطاقة.',
      ),
      _WhatsNewEntry(
        icon: Icons.info_rounded,
        title: 'فضل الذكر ومعناه',
        description:
            'اعرف فضل الذكر ومعناه من زر المعلومات، واختر خط الأذكار والرقية.',
      ),
      _WhatsNewEntry(
        icon: Icons.mosque_rounded,
        title: 'مركز «عبادة» في الرئيسية',
        description:
            'السبحة وأيام الصيام ووقت لله والمناسبات في شبكة صور دهبية واحدة، والأذكار في الرئيسية وتنبيهات الصلاة على النبي في المزيد، والمصحف الشخصي من جوه المصحف نفسه.',
      ),
      _WhatsNewEntry(
        icon: Icons.widgets_rounded,
        title: 'ويدجت السبحة وذكر اليوم',
        description:
            'عدّ التسبيح من الشاشة الرئيسية دون فتح التطبيق، وشاهد ذكرًا متجددًا كل يوم.',
      ),
      _WhatsNewEntry(
        icon: Icons.event_repeat_rounded,
        title: 'إصلاح تذكيرات القضاء والعبادات',
        description:
            'إصلاح تذكير قضاء الصيام وساعات الهدوء والمذهب وخيارات القيام وصيام الاثنين والخميس.',
      ),
    ],
  ),
  _WhatsNewGroup(
    title: 'حاسب نفسك والتاريخ والمزامنة',
    icon: Icons.sync_rounded,
    entries: [
      _WhatsNewEntry(
        icon: Icons.check_circle_rounded,
        title: 'تحسينات شاشة حاسب نفسك',
        description:
            'إصلاح احتساب الصلوات المستقبلية التي لم يحن وقتها، ومنع التعليم الخاطئ على أوراد الختمة والكهف من خارج المصحف، وتعديل حساب تأخير الختمة بناءً على اليوم المدني.',
      ),
      _WhatsNewEntry(
        icon: Icons.checklist_rounded,
        title: 'احتساب الختمات في إنجاز "حاسب نفسك" والخط القرآني',
        description:
            'احتساب أوراد الختمات النشطة وسورة الكهف تلقائياً في نسبة الإنجاز اليومي بمجرد إتمام الورد، مع تزيين العناوين بالخط القرآني الأصيل.',
      ),
      _WhatsNewEntry(
        icon: Icons.calendar_today_rounded,
        title: 'تثبيت وقفل التاريخ الهجري المصري طوال الشهر',
        description:
            'تثبيت التاريخ الرسمي لجمهورية مصر العربية تلقائياً من دار الإفتاء وهيئة المساحة، وقفل الإزاحة طوال أيام الشهر حتى يوم 29 لضمان أقصى درجات الدقة والاستقرار.',
      ),
      _WhatsNewEntry(
        icon: Icons.sync_rounded,
        title: 'مزامنة شاشة "حاسب نفسك" التلقائية في الخلفية',
        description:
            'حساب إنجاز اليوم والصلوات وحفظها فورياً من خلال شاشة القفل والإشعارات بدون الحاجة لفتح الشاشة، مع تصفير نظيف كل فجر وحماية السلاسل التاريخية.',
      ),
      _WhatsNewEntry(
        icon: Icons.today_rounded,
        title: 'يوم صلاة واحد ومتسق',
        description:
            'توحيد حساب اليوم بين صلاتي وحاسب نفسك من الفجر، ومنع تعليم صلاة لم يحن وقتها.',
      ),
      _WhatsNewEntry(
        icon: Icons.calendar_month_rounded,
        title: 'التاريخ المصري يتبع دار الإفتاء',
        description:
            'تُحدّث دار الإفتاء التاريخ المصري يوميًا، وتعمل هيئة المساحة كنسخة احتياطية، مع التحديث بعد تشغيل الهاتف.',
      ),
      _WhatsNewEntry(
        icon: Icons.cloud_done_rounded,
        title: 'مزامنة Drive والتحقق من النسخة',
        description:
            'تعمل المزامنة في الخلفية بعد تسجيل الدخول مرة واحدة، ويمكنك فحص النسخة الاحتياطية وقراءة ملخصها دون تغيير بياناتك.',
      ),
    ],
  ),
  _WhatsNewGroup(
    title: 'التصميم والمشاركة',
    icon: Icons.design_services_rounded,
    entries: [
      _WhatsNewEntry(
        icon: Icons.image_rounded,
        title: 'تبسيط اسم التطبيق في صور المشاركة',
        description:
            'أزلنا عبارة «صنع بواسطة» من تذييل الصورة، ليظهر «تطبيق عباد الرحمن» فقط.',
      ),
      _WhatsNewEntry(
        icon: Icons.stay_current_portrait_rounded,
        title: 'وضع ستوري واتساب (9:16) فائق الدقة لأيام الصيام',
        description:
            'مشاركة بطاقات صيام التطوع بحجم ستوري كامل (9:16) وبدقة تصل إلى 4K فائقة الوضوح وبأبعاد 1080×1920 القياسية بدون أي بكسلة أو هوامش سوداء، مع إرفاق 29 نية مباركة لصيام التطوع.',
      ),
      _WhatsNewEntry(
        icon: Icons.dark_mode_rounded,
        title: 'التوافق الكامل مع الخلفيات السوداء والداكنة',
        description:
            'عند اختيار خلفية سوداء أو داكنة لتصميم الصيام، تتناسق البطاقات وصناديق النوايا تلقائياً باللون الفحمي الفاخر والخطوط الذهبية والكريمة بدون ظهور مربعات بيضاء داخلية.',
      ),
      _WhatsNewEntry(
        icon: Icons.dashboard_customize_rounded,
        title: 'ترتيب أوضح للمزيد والدعم',
        description:
            'الإعدادات والدعم وعن التطبيق منفصلة، مع دليل المميزات وسجل التطبيق وتشخيص أوقات الصلاة داخل الدعم.',
      ),
      _WhatsNewEntry(
        icon: Icons.auto_awesome_mosaic_rounded,
        title: 'بداية توحيد شكل التطبيق',
        description:
            'صفحة اختيار الأذكار بالتنسيق الجديد، وخلفية ليلية سوداء صافية دون خلفيات رمادية.',
      ),
    ],
  ),
];
