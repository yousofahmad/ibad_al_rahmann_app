import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter/services.dart'; // ضروري عشان النسخ Clipboard
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'dart:convert';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/helpers/azkar_font_helper.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';

class RuqyahScreen extends StatefulWidget {
  const RuqyahScreen({super.key});

  @override
  State<RuqyahScreen> createState() => _RuqyahScreenState();
}

class _RuqyahScreenState extends State<RuqyahScreen> {
  Future<List<dynamic>> loadRuqyah() async {
    try {
      String jsonString = await rootBundle.loadString(
        'assets/data/ruqyah.json',
      );
      return json.decode(jsonString);
    } catch (e) {
      debugPrint("خطأ في تحميل الرقية: $e");
      return [];
    }
  }

  // دالة النسخ
  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    GoldToast.show(context, "تم نسخ النص بنجاح");
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;

    return Scaffold(
      backgroundColor: bgColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          'الرقية الشرعية',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
            color: AppTokens.darkCardWarm,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppTokens.darkCardWarm),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppTokens.cFFF2D69D,
                AppTokens.goldBright,
                AppTokens.goldFrame,
              ],
            ),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(30.r)),
          ),
        ),
      ),
      body: SafeArea(
        child: FutureBuilder<List<dynamic>>(
          future: loadRuqyah(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return ListView.builder(
                padding: EdgeInsets.all(16.w),
                itemCount: 6,
                itemBuilder: (_, __) => AppSkeleton.card(height: 100.h),
              );
            } else if (snapshot.hasError ||
                !snapshot.hasData ||
                snapshot.data!.isEmpty) {
              return Center(
                child: Text(
                  "لا توجد بيانات",
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    color: textColor,
                  ),
                ),
              );
            }

            final ruqyahList = snapshot.data!;

            return ListView.builder(
              padding: EdgeInsets.fromLTRB(15.w, 10.h, 15.w, 15.h),
              physics: const BouncingScrollPhysics(),
              itemCount: ruqyahList.length,
              itemBuilder: (context, index) {
                final item = ruqyahList[index];
                final text =
                    item['zekr'] ??
                    item['ARABIC_TEXT'] ??
                    item['content'] ??
                    '';

                return GoldCard(
                  margin: EdgeInsets.only(bottom: 15.h),
                  padding: EdgeInsets.all(20.w),
                  borderRadius: BorderRadius.circular(20.r),
                  child: Column(
                    children: [
                      Text(
                        text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          // Raddid #3: ruqyah text follows the font chosen
                          // in settings (Amiri before this setting existed).
                          fontFamily: AzkarFontHelper.currentFamily(),
                          fontSize: 22.sp,
                          height: 1.8,
                          color: textColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),

                      SizedBox(height: 15.h),
                      Divider(
                        color:
                            (Theme.of(context).brightness == Brightness.dark
                                    ? AppTokens.goldBright
                                    : AppTokens.goldOnLight)
                                .withValues(alpha: 0.3),
                      ),

                      // زر النسخ الجديد
                      GoldCard(
                        onTap: () => _copyToClipboard(text),
                        padding: EdgeInsets.symmetric(
                          horizontal: 20.w,
                          vertical: 8.h,
                        ),
                        borderRadius: BorderRadius.circular(20.r),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              "نسخ",
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                color: isDark
                                    ? AppTokens.goldBright
                                    : AppTokens.goldOnLight,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(width: 8.w),
                            Icon(
                              Icons.copy,
                              color:
                                  (Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? AppTokens.goldBright
                                  : AppTokens.goldOnLight),
                              size: 18.w,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
