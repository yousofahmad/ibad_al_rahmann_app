import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';

class AppColors {
  // Original Colors from flutter_quran_app-main
  static const white = AppTokens.white;
  static const black = AppTokens.black;
  static const green = AppTokens.cFF2FBAAF;

  static const lightGrey = AppTokens.lightGreyWarm;
  static const lightYellow = AppTokens.cFFF5EDDF;
  static const greyYellow = AppTokens.cFFC3C7B9;
  static const darkYellow = AppTokens.cFF96895D;
  static const lime = AppTokens.cFFACBD97;

  static const darkBrown = AppTokens.cFF653811;

  static const darkGreen = AppTokens.cFF212B0E;
  static const lightGreen = AppTokens.cFF2C361B;
  static const greenShadow = AppTokens.cFF1A240C;

  static const cyan = AppTokens.cFF002928;
  static const darkCyan = AppTokens.cFF002122;
  static const lightCyan = AppTokens.cFF0B3333;
  static const outlineCyan = AppTokens.cFF476366;

  static const red = AppTokens.cFF290000;
  static const darkRed = AppTokens.cFF210100;
  static const lightRed = AppTokens.cFF330E0C;
  static const outlineRed = AppTokens.outlineRedDark;

  static const blue = AppTokens.cFF162238;
  static const darkBlue = AppTokens.cFF121B2E;
  static const lightBlue = AppTokens.cFF202C42;
  static const outlineBlue = AppTokens.cFF555F70;

  // Added Compatibility Colors
  /// Bright metallic gold (frame-gradient family). The old flat
  /// tan #D0A871 was eliminated app-wide (Yousef 2026-12-19);
  /// Mushaf / azkar reader / صلاتي meanings keep their own colours.
  static const Color primaryGold = AppTokens.goldBright;
  static const Color lightGold = AppTokens.cFFFBD182;

  /// Gold darkened for text/icons on light surfaces: primaryGold on
  /// white is ~1.5:1, this clears the 4.5:1 text-contrast floor.
  /// On dark surfaces primaryGold itself already clears 4.5:1.
  static const Color goldOnLight = AppTokens.goldOnLight;
  static const Color peach = AppTokens.cFFF5CD87;
  static const Color grey = AppTokens.cFF8E8D8B;
  static const Color transparent = AppTokens.transparent;
  static const Color white2 = AppTokens.white; // Pure white if needed

  static const Gradient goldGradient = LinearGradient(
    colors: [primaryGold, lightGold],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
