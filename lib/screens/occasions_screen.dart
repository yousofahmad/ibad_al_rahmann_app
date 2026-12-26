import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:intl/intl.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class OccasionsScreen extends StatefulWidget {
  const OccasionsScreen({super.key});

  @override
  State<OccasionsScreen> createState() => _OccasionsScreenState();
}

class _OccasionsScreenState extends State<OccasionsScreen> {
  // Event Definition
  final List<_IslamicEvent> _events = [
    _IslamicEvent("رأس السنة الهجرية", 1, 1),
    _IslamicEvent("يوم عاشوراء", 1, 10),
    _IslamicEvent("بداية شهر رمضان", 9, 1),
    _IslamicEvent("عيد الفطر المبارك", 10, 1),
    _IslamicEvent("يوم عرفة", 12, 9),
    _IslamicEvent("عيد الأضحى المبارك", 12, 10),
  ];

  @override
  Widget build(BuildContext context) {
    // Current Date with user's hijri offset
    final now = DateTime.now();
    final prayerService = PrayerService();
    final nowH = PrayerService.getHijriWithOffset(
      prayerService.hijriOffset,
      now,
    );
    final int currentYear = nowH.hYear;

    // Calculate all events for the current Hijri year
    List<_IslamicEventDisplay> yearEvents = [];

    // Reference start of the CURRENT Hijri year
    final refStartG = PrayerService.hijriToGregorianDate(currentYear, 1, 1);

    for (var event in _events) {
      DateTime gregDate = PrayerService.hijriToGregorianDate(
        currentYear,
        event.hMonth,
        event.hDay,
      );

      final nowGreg = DateTime(now.year, now.month, now.day);
      final eventGregOnly = DateTime(
        gregDate.year,
        gregDate.month,
        gregDate.day,
      );
      int daysDiff = eventGregOnly.difference(nowGreg).inDays;

      // If event passed this year, show it for next year
      if (daysDiff < 0) {
        gregDate = PrayerService.hijriToGregorianDate(
          currentYear + 1,
          event.hMonth,
          event.hDay,
        );
        daysDiff = DateTime(
          gregDate.year,
          gregDate.month,
          gregDate.day,
        ).difference(nowGreg).inDays;
      }

      final hDate = PrayerService.getHijriWithOffset(
        prayerService.hijriOffset,
        gregDate,
      );

      // Progress calculation: Distance from CURRENT year start to event vs now
      double totalDaysFromRef = gregDate
          .difference(refStartG)
          .inDays
          .toDouble();
      double passedDaysFromRef = now.difference(refStartG).inDays.toDouble();
      double progress = (passedDaysFromRef / totalDaysFromRef).clamp(0.0, 1.0);

      yearEvents.add(
        _IslamicEventDisplay(event.title, daysDiff, hDate, gregDate, progress),
      );
    }

    // Sort by days left
    yearEvents.sort((a, b) => a.daysLeft.compareTo(b.daysLeft));

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final goldColor = context.goldText;

    return Scaffold(
      backgroundColor: isDark ? AppTokens.black : AppTokens.cFFF8F9FA,
      appBar: AppBar(
        title: Text(
          "المناسبات الإسلامية",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: goldColor,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: goldColor),
      ),
      body: ListView.builder(
        padding: EdgeInsets.all(16.w),
        itemCount: yearEvents.length,
        itemBuilder: (context, index) {
          return _buildEventCard(
            yearEvents[index],
            isDark,
            goldColor,
            index == 0,
          );
        },
      ),
    );
  }

  Widget _buildEventCard(
    _IslamicEventDisplay event,
    bool isDark,
    Color goldColor,
    bool isNext,
  ) {
    final textColor = isDark ? AppTokens.white : AppTokens.black;

    // Enforce gold color as the active color for this screen per user request
    final Color activeColor = goldColor;

    // Background colors for the progress parts
    final Color filledPartColor = activeColor.withValues(
      alpha: isDark ? 0.25 : 0.15,
    );
    final Color emptyPartColor = isDark
        ? AppTokens.white.withValues(alpha: 0.03)
        : AppTokens.greyMaterial.withValues(alpha: 0.05);

    final textGold = isDark ? activeColor : AppTokens.goldOnLight;
    return GoldCard(
      margin: EdgeInsets.only(bottom: 16.h),
      borderRadius: BorderRadius.circular(20.r),
      emphasized: isNext,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20.r),
        child: Stack(
          children: [
            // Progress Fill Layer (Empty part as base)
            Positioned.fill(child: Container(color: emptyPartColor)),
            // Progress Fill Layer (Filled part)
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerRight,
                child: FractionallySizedBox(
                  widthFactor: event.progress,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          filledPartColor,
                          filledPartColor.withValues(alpha: 0.6),
                        ],
                        begin: Alignment.centerRight,
                        end: Alignment.centerLeft,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Content Layer
            Padding(
              padding: EdgeInsets.all(20.w),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          event.title,
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            color: isNext ? textGold : textColor,
                            fontSize: 18.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 6.h),
                        Row(
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 14.sp,
                              color:
                                  (Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? AppTokens.goldCream
                                  : AppTokens.goldOnLight),
                            ),
                            SizedBox(width: 6.w),
                            Text(
                              DateFormat(
                                'd MMMM yyyy',
                                'ar',
                              ).format(event.gregDate),
                              style: TextStyle(
                                fontFamily: AppConsts.cairo,
                                color: context.mutedText,
                                fontSize: 13.sp,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 2.h),
                        Row(
                          children: [
                            Icon(
                              Icons.history_toggle_off_outlined,
                              size: 14.sp,
                              color:
                                  (Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? AppTokens.goldCream
                                  : AppTokens.goldOnLight),
                            ),
                            SizedBox(width: 6.w),
                            Text(
                              "${event.hijriDate.hDay} ${event.hijriDate.longMonthName} ${event.hijriDate.hYear}",
                              style: TextStyle(
                                fontFamily: AppConsts.cairo,
                                color: context.mutedText,
                                fontSize: 13.sp,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14.w,
                          vertical: 8.h,
                        ),
                        decoration: BoxDecoration(
                          color: isNext
                              ? activeColor
                              : activeColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14.r),
                          boxShadow: isNext
                              ? [
                                  BoxShadow(
                                    color: activeColor.withValues(alpha: 0.3),
                                    blurRadius: 8.r,
                                    offset: Offset(0, 3.h),
                                  ),
                                ]
                              : null,
                        ),
                        child: Text(
                          event.daysLeft == 0
                              ? "اليوم"
                              : "باقي ${event.daysLeft} يوم",
                          style: TextStyle(
                            fontFamily: AppConsts.cairo,
                            color: isNext ? AppTokens.inkOnGold : textGold,
                            fontSize: 13.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      SizedBox(height: 8.h),
                      Text(
                        "${(event.progress * 100).toInt()}%",
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          color: textGold,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IslamicEvent {
  final String title;
  final int hMonth;
  final int hDay;

  _IslamicEvent(this.title, this.hMonth, this.hDay);
}

class _IslamicEventDisplay {
  final String title;
  final int daysLeft;
  final HijriCalendar hijriDate;
  final DateTime gregDate;
  final double progress;

  _IslamicEventDisplay(
    this.title,
    this.daysLeft,
    this.hijriDate,
    this.gregDate,
    this.progress,
  );
}
