import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class AppLoadingDialog {
  static DialogRoute<void> createRoute(
    BuildContext context, {
    required String message,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Center(
          child: Container(
            margin: EdgeInsets.symmetric(horizontal: 32.w),
            padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 18.h),
            decoration: BoxDecoration(
              color: isDark
                  ? AppTokens.darkSurfaceWarm
                  : AppTokens.goldContainerLight,
              border: Border.all(
                color: isDark ? AppTokens.goldBright : AppTokens.goldFrame,
                width: 1.5,
              ),
              borderRadius: BorderRadius.circular(16.r),
              boxShadow: [
                BoxShadow(
                  color: AppTokens.goldFrame.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 24.w,
                  height: 24.w,
                  child: CircularProgressIndicator(
                    color: context.goldText,
                    strokeWidth: 2.5,
                  ),
                ),
                SizedBox(width: 16.w),
                Flexible(
                  child: Text(
                    message,
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppTokens.goldCream : AppTokens.warmBlack,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static void show(BuildContext context, {required String message}) {
    Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(createRoute(context, message: message));
  }

  static void hide(BuildContext context) {
    if (Navigator.of(context, rootNavigator: true).canPop()) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }
}
