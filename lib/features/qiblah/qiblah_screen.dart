import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/screen_details.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/widgets_ext.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/features/qiblah/qiblah_compass.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:flutter/services.dart';

class QiblahScreen extends StatefulWidget {
  const QiblahScreen({super.key});

  @override
  State<QiblahScreen> createState() => _QiblahScreenState();
}

class _QiblahScreenState extends State<QiblahScreen> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topBarHeight = context.isLandscape ? 350.h : 280.h;
    return Scaffold(
      body: Column(
        children: [
          // ─── Header ──────────────────────────────────────────
          SizedBox(
            height: topBarHeight,
            child: Stack(
              children: [
                // Metallic-gold header (Yousef 2026-12-20: flat gold
                // header did not match the new design). Same curved
                // shape/height as before, Laz2a metallic gradient,
                // dark readable title inside a dark pill.
                ClipPath(
                  clipper: const _QiblaHeaderClipper(),
                  child: Container(
                    width: double.infinity,
                    height: topBarHeight,
                    decoration: BoxDecoration(
                      gradient: MetallicGold.gradient(),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Center(
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 20),
                          padding: EdgeInsets.symmetric(
                            horizontal: 48.w,
                            vertical: 8.h,
                          ),
                          decoration: BoxDecoration(
                            color: AppTokens.darkSurfaceWarm,
                            borderRadius: BorderRadius.circular(100),
                            border: Border.all(
                              color: MetallicGold.brightGold,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            'القبلة',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 34.sp,
                              fontWeight: FontWeight.bold,
                              color: MetallicGold.brightGold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ─── Compass (Expanded = يأخذ كل المساحة المتبقية) ──
          const Expanded(child: QiblahCompass()),

          // ─── Note text at the bottom ──────────────────────────
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
              child: Text(
                "يشير السهم إلى اتجاه القبلة. وللحصول على نتيجة دقيقة حرّك جهازك يمينًا أو يسارًا بشكل دائري.\nواحرص على أن يكون جهازك بعيدًا عن أي أجهزة إلكترونية أو مجال مغناطيسي حول الجهاز؛ حتى لا يؤثر ذلك في دقة البوصلة.",
                style: TextStyle(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldSoft
                      : AppTokens.goldOnLight,
                  fontSize: 12.sp,
                  height: 1.5,
                  fontFamily: 'Cairo',
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ).withSafeArea(),
    );
  }
}

class _QiblaHeaderClipper extends CustomClipper<Path> {
  const _QiblaHeaderClipper();

  @override
  Path getClip(Size size) {
    final path = Path()
      ..lineTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..quadraticBezierTo(size.width / 2, size.height - 120.h, 0, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => false;
}
