import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';

class QadaListScreen extends StatefulWidget {
  const QadaListScreen({super.key});

  @override
  State<QadaListScreen> createState() => _QadaListScreenState();
}

class _QadaListScreenState extends State<QadaListScreen> {
  final Map<int, bool> _missedDays = {};
  int _currentRamadanYear = 1445;

  @override
  void initState() {
    super.initState();
    final prayerService = PrayerService();
    final hijri = PrayerService.getHijriWithOffset(
      prayerService.hijriOffset,
      DateTime.now(),
    );
    // Until the 1st of the next Ramadan (Month 9) arrives, we track the preceding Ramadan
    _currentRamadanYear = hijri.hMonth >= 9 ? hijri.hYear : hijri.hYear - 1;
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = CacheHelper.prefs;
    setState(() {
      for (int i = 1; i <= 30; i++) {
        _missedDays[i] =
            prefs.getBool('qada_${_currentRamadanYear}_$i') ?? false;
      }
    });
  }

  Future<void> _toggleDay(int day, bool? value) async {
    if (value == null) return;
    final prefs = CacheHelper.prefs;
    await prefs.setBool('qada_${_currentRamadanYear}_$day', value);
    setState(() {
      _missedDays[day] = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final prayerService = PrayerService();
    final now = PrayerService.getHijriWithOffset(
      prayerService.hijriOffset,
      DateTime.now(),
    );
    bool isRamadan = now.hMonth == 9;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppTokens.black : AppTokens.creamLight,
      appBar: AppBar(
        title: Text(
          "سجل القضاء",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldBright
                : AppTokens.goldOnLight),
            fontWeight: FontWeight.bold,
            fontSize: 18.sp,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        iconTheme: const IconThemeData(color: AppTokens.goldBright),
        elevation: 0,
      ),
      body: Column(
        children: [
          GoldCard(
            margin: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 0),
            padding: EdgeInsets.all(16.w),
            borderRadius: BorderRadius.circular(16.r),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "عدد الأيام الفائتة: ${_missedDays.values.where((e) => e).length}",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        color: isDark ? AppTokens.white : AppTokens.black,
                        fontSize: 16.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      "رمضان $_currentRamadanYear",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldBright
                            : AppTokens.goldOnLight),
                        fontSize: 14.sp,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: 30,
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
              itemBuilder: (context, index) {
                int day = index + 1;

                // Future Lock Logic:
                // Only lock days ahead of today IF we are currently in Ramadan.
                // Otherwise (months 10-12 and months 1-8 of the new year), all 30 days are past and active for Qadaa.
                bool isFuture = false;
                if (isRamadan) {
                  if (day > now.hDay) {
                    isFuture = true;
                  }
                }

                return GoldCard(
                  margin: EdgeInsets.only(bottom: 10.h),
                  borderRadius: BorderRadius.circular(10.r),
                  emphasized: _missedDays[day] ?? false,
                  child: ListTile(
                    tileColor: AppTokens.transparent,
                    enabled: !isFuture,
                    title: Text(
                      "رمضان $day",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        color: isFuture
                            ? (isDark ? AppTokens.white54 : AppTokens.disabledOnDark)
                            : (isDark ? AppTokens.white : AppTokens.black),
                        fontWeight: FontWeight.bold,
                        fontSize: 16.sp,
                      ),
                    ),
                    subtitle: isFuture
                        ? Text(
                            "لم يأتِ بعد",
                            style: TextStyle(
                              fontFamily: AppConsts.expoArabic,
                              color: isDark
                                  ? AppTokens.white54
                                  : AppTokens.black87,
                              fontSize: 10.sp,
                            ),
                          )
                        : null,
                    trailing: Transform.scale(
                      scale: 1.2,
                      child: Checkbox(
                        value: _missedDays[day] ?? false,
                        fillColor: WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return AppTokens.goldBright;
                          }
                          return isDark ? AppTokens.white24 : AppTokens.black12;
                        }),
                        checkColor: AppTokens.black,
                        onChanged: isFuture ? null : (v) => _toggleDay(day, v),
                        shape: const CircleBorder(),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
