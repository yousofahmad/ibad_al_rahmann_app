import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';

class AppColors {
  // Compatibility aliases only. The legacy green/cyan/blue/brown/grey
  // palette was deleted 2026-12-29: one gold theme app-wide, Mushaf
  // keeps its own theme, semantic Salati colours live in AppTokens.
  static const white = AppTokens.white;
  static const black = AppTokens.black;

  // Added Compatibility Colors
  /// Bright metallic gold (frame-gradient family). The old flat
  /// tan #D0A871 was eliminated app-wide (Yousef 2026-12-19);
  /// Mushaf / azkar reader / صلاتي meanings keep their own colours.
  static const Color primaryGold = AppTokens.goldBright;
  static const Color lightGold = AppTokens.goldMid;

  /// Gold darkened for text/icons on light surfaces: primaryGold on
  /// white is ~1.5:1, this clears the 4.5:1 text-contrast floor.
  /// On dark surfaces primaryGold itself already clears 4.5:1.
  static const Color goldOnLight = AppTokens.goldOnLight;
  static const Color transparent = AppTokens.transparent;
  static const Color white2 = AppTokens.white; // Pure white if needed

  static const Gradient goldGradient = LinearGradient(
    colors: [primaryGold, lightGold],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
