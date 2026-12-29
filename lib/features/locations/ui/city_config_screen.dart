import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/features/locations/models/city_profile.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/widgets/timing_save_toast.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_dropdown_button.dart';

class CityConfigScreen extends StatefulWidget {
  final CityProfile city;

  const CityConfigScreen({super.key, required this.city});

  @override
  State<CityConfigScreen> createState() => _CityConfigScreenState();
}

class _CityConfigScreenState extends State<CityConfigScreen> {
  late String _method;
  late String _madhab;
  late Map<String, int> _offsets;

  @override
  void initState() {
    super.initState();
    _method = widget.city.calculationMethod;
    _madhab = widget.city.madhab;
    _offsets = Map.from(widget.city.offsets);
  }

  void _save() {
    CityProfile updated = widget.city.copyWith(
      calculationMethod: _method,
      madhab: _madhab,
      offsets: _offsets,
    );
    final rootOverlay = Overlay.of(context, rootOverlay: true);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    Navigator.pop(context);
    TimingSaveToast.runOnOverlay(
      rootOverlay,
      () => PrayerService().updateCity(updated),
      reduceMotion: reduceMotion,
      bottomInset: bottomInset,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;
    return Scaffold(
      backgroundColor: isDark ? AppTokens.black : AppTokens.creamLight,
      appBar: AppBar(
        title: Text(
          widget.city.name,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: gold,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: gold),
        actions: [IconButton(icon: const Icon(Icons.check), onPressed: _save)],
      ),
      body: ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          // Section A: General Settings
          _buildSectionHeader("الإعدادات العامة"),
          _buildMethodDropdown(),
          SizedBox(height: 16.h),
          _buildMadhabSwitch(),

          SizedBox(height: 32.h),

          // Section B: Manual Offsets
          _buildSectionHeader("تعديل المواقيت (دقائق)"),
          ..._offsets.keys.map((prayer) => _buildOffsetRow(prayer)),

          SizedBox(height: 32.h),
          _buildDeleteButton(),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: 16.h),
      child: Text(
        title,
        style: TextStyle(
          fontFamily: AppConsts.expoArabic,
          color: Theme.of(context).brightness == Brightness.dark
              ? AppTokens.white
              : AppTokens.black87,
          fontSize: 18.sp,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildMethodDropdown() {
    // Basic mapping, can be expanded
    final methods = {
      'egypt': 'الهيئة المصرية العامة للمساحة',
      'makkah': 'أم القرى (مكة المكرمة)',
      'karachi': 'جامعة العلوم الإسلامية بكراتشي',
      'isna': 'أمريكا الشمالية (ISNA)',
      'mwl': 'رابطة العالم الإسلامي',
      'dubai': 'دبي',
      'kuwait': 'الكويت',
      'qatar': 'قطر',
    };

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GoldCard(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      borderRadius: BorderRadius.circular(12),
      child: DropdownButtonHideUnderline(
        child: GoldDropdownButton<String>(
          alignment: AlignmentDirectional.center,
          value: methods.containsKey(_method) ? _method : 'egypt',
          iconEnabledColor: isDark
              ? AppTokens.goldBright
              : AppTokens.goldOnLight,
          isExpanded: true,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: isDark ? AppTokens.white : AppTokens.black87,
            fontSize: 14.sp,
          ),
          items: methods.keys.map((key) {
            return DropdownMenuItem(
              value: key,
              child: Text(
                methods[key]!,
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
              ),
            );
          }).toList(),
          onChanged: (val) {
            if (val != null) setState(() => _method = val);
          },
        ),
      ),
    );
  }

  Widget _buildMadhabSwitch() {
    return MetallicSegmentedButton<String>(
      segments: [
        ButtonSegment(
          value: 'shafi',
          label: Text(
            "جمهور (شافعي/مالكي/حنبلي)",
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
              fontSize: 12.sp,
            ),
          ),
        ),
        ButtonSegment(
          value: 'hanafi',
          label: Text(
            "حنفي (العصر)",
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
              fontSize: 12.sp,
            ),
          ),
        ),
      ],
      selected: {_madhab == 'hanafi' ? 'hanafi' : 'shafi'},
      onSelectionChanged: (s) => setState(() => _madhab = s.first),
    );
  }

  Widget _buildOffsetRow(String prayerKey) {
    // Map internal key to Arabic
    final names = {
      'Fajr': 'الفجر',
      'Sunrise': 'الشروق',
      'Dhuhr': 'الظهر',
      'Asr': 'العصر',
      'Maghrib': 'المغرب',
      'Isha': 'العشاء',
    };

    int val = _offsets[prayerKey] ?? 0;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = isDark ? AppTokens.goldBright : AppTokens.goldOnLight;
    return GoldCard(
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
      borderRadius: BorderRadius.circular(12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            names[prayerKey] ?? prayerKey,
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              color: isDark ? AppTokens.white : AppTokens.black87,
              fontSize: 16.sp,
            ),
          ),
          Row(
            children: [
              IconButton(
                icon: Icon(Icons.remove_circle_outline, color: gold),
                onPressed: () => setState(() {
                  _offsets[prayerKey] = val - 1;
                }),
              ),
              SizedBox(
                width: 40.w,
                child: Text(
                  "$val",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    color: isDark ? AppTokens.white : AppTokens.black87,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.add_circle_outline, color: gold),
                onPressed: () => setState(() {
                  _offsets[prayerKey] = val + 1;
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeleteButton() {
    return TextButton.icon(
      label: Text(
        "حذف المدينة",
        style: TextStyle(
          fontFamily: AppConsts.expoArabic,
          color: context.redText,
        ),
      ),
      icon: Icon(Icons.delete, color: context.redText),
      onPressed: () async {
        // Confirm dialog
        bool? confirm = await showDialog(
          context: context,
          builder: (_) => GoldAlertDialog(
            backgroundColor: AppTokens.darkSurfaceWarm,
            title: const Text(
              "حذف المدينة",
              style: TextStyle(
                color: AppTokens.white,
                fontFamily: AppConsts.expoArabic,
              ),
            ),
            content: const Text(
              "هل أنت متأكد من حذف هذه المدينة؟",
              style: TextStyle(
                color: AppTokens.white70,
                fontFamily: AppConsts.expoArabic,
              ),
            ),
            actions: [
              TextButton(
                child: const Text(
                  "إلغاء",
                  style: TextStyle(
                    color: AppTokens.goldSoft,
                    fontFamily: AppConsts.expoArabic,
                  ),
                ),
                onPressed: () => Navigator.pop(context, false),
              ),
              TextButton(
                child: Text(
                  "حذف",
                  style: TextStyle(
                    color: context.redText,
                    fontFamily: AppConsts.expoArabic,
                  ),
                ),
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
        );

        if (confirm == true && mounted) {
          final rootOverlay = Overlay.of(context, rootOverlay: true);
          final reduceMotion = MediaQuery.disableAnimationsOf(context);
          final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
          Navigator.pop(context);
          TimingSaveToast.runOnOverlay(
            rootOverlay,
            () => PrayerService().removeCity(widget.city.id),
            reduceMotion: reduceMotion,
            bottomInset: bottomInset,
          );
        }
      },
    );
  }
}
