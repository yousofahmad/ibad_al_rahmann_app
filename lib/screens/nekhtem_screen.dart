import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/screens/widgets/nekhtem_settings_section.dart';

/// نختم — آية عند فتح الهاتف.
///
/// Nekhtem is the ayah overlay only (the «الحفظ والتسميع» screen was
/// deleted 2026-12-11); everything it needs — overlay enable + time
/// window, position, reciter/downloads, stats, tafsir, after-ayah
/// behaviour — lives in [NekhtemSettingsSection], which Settings also
/// shows. This screen is the entry point from the الورد tab (Yousef,
/// 2026-12-14: «نختم بقي شوفلها مكان تاني كويس ممكن تكون في خانة
/// الورد»): Nekhtem is a khatma read ayah-by-ayah, so it sits with the
/// Wird/khatma area instead of only inside Settings. Same section
/// widget in both places — one source of truth, nothing duplicated.
class NekhtemScreen extends StatelessWidget {
  const NekhtemScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'نختم — آية عند فتح الهاتف',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: Color(0xFFD0A871),
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16.w),
        child: const NekhtemSettingsSection(),
      ),
    );
  }
}
