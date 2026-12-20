import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Font/size styles only — NO baked-in text colour (rule 65):
/// a fixed white/black/peach here is invisible in one mode.
/// Colour comes from the theme or an explicit paired colour
/// (context.goldText / redText / ...) at the call site.
class AppStyles {
  static TextStyle style14u = TextStyle(
    fontSize: 14.sp,
    fontFamily: AppConsts.uthmanic,
  );
  static TextStyle style14e = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 14.sp,
  );
  static TextStyle style18e = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 18.sp,
  );

  static TextStyle style18u = TextStyle(
    fontSize: 18.sp,
    fontFamily: AppConsts.uthmanic,
  );

  static TextStyle style22u = TextStyle(
    fontSize: 22.sp,
    fontFamily: AppConsts.uthmanic,
  );
  static TextStyle style24u = TextStyle(
    fontSize: 24.sp,
    fontFamily: AppConsts.uthmanic,
  );
  static TextStyle style12expo = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 12.sp,
    fontWeight: FontWeight.bold,
  );
  static TextStyle style22expo = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 22.sp,
    fontWeight: FontWeight.bold,
  );
  static TextStyle style26expo = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 26.sp,
    fontWeight: FontWeight.bold,
  );

  static TextStyle style28l = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 28.sp,
    fontWeight: FontWeight.w800,
  );

  static TextStyle style42l = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 42.sp,
    fontWeight: FontWeight.w700,
  );

  static TextStyle style30 = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 30.sp,
    fontWeight: FontWeight.bold,
  );

  static TextStyle style26 = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 26.sp,
    fontWeight: FontWeight.normal,
  );

  static TextStyle style20 = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 20.sp,
    fontWeight: FontWeight.bold,
  );

  static TextStyle style16 = TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 16.sp,
    fontWeight: FontWeight.normal,
  );
  static TextStyle style14harmattan = TextStyle(
    fontFamily: AppConsts.harmattan,
    fontSize: 14.sp,
    fontWeight: FontWeight.bold,
  );
  static TextStyle style18harmattan = TextStyle(
    fontFamily: AppConsts.harmattan,
    fontSize: 18.sp,
  );
  static TextStyle style20harmattan = TextStyle(
    fontFamily: AppConsts.harmattan,
    fontSize: 20.sp,
    fontWeight: FontWeight.bold,
  );

  static TextStyle style24harmattan = TextStyle(
    fontFamily: AppConsts.harmattan,
    fontSize: 24.sp,
    fontWeight: FontWeight.bold,
  );

  static TextStyle style16BFantezy = TextStyle(
    fontFamily: AppConsts.bfantezy,
    fontSize: 16.sp,
  );

  static TextStyle style20BFantezy = TextStyle(
    fontFamily: AppConsts.bfantezy,
    fontSize: 20.sp,
  );

  static TextStyle style28harmattan = TextStyle(
    fontFamily: AppConsts.harmattan,
    fontSize: 28.sp,
    fontWeight: FontWeight.w500,
  );
  static TextStyle style30harmattan = TextStyle(
    fontFamily: AppConsts.harmattan,
    fontSize: 30.sp,
    fontWeight: FontWeight.bold,
  );
}
