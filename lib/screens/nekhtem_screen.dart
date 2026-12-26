import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/screens/widgets/nekhtem_settings_section.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

/// «آية عند فتح القفل».
///
/// The feature is the ayah overlay only (the «الحفظ والتسميع» screen
/// was deleted 2026-12-11); everything it needs — overlay enable +
/// time window, position, reciter/downloads, stats, tafsir, after-ayah
/// behaviour — lives in [NekhtemSettingsSection]. This screen is its
/// only entry point, from the الورد اليومي tab (Yousef, 2026-12-16:
/// remove it from Settings and keep it in الورد only).
class NekhtemScreen extends StatelessWidget {
  const NekhtemScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'آية عند فتح القفل',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: context.goldText,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16.w),
        child: const NekhtemSettingsSection(),
      ),
    );
  }
}
