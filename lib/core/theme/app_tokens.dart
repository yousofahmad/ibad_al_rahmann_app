import 'package:flutter/material.dart';

/// THE unified theme token file for the whole app (Yousef 2026-12-25,
/// hardened 2026-12-29): every screen colour comes from here; no raw
/// Color()/Colors. and no renamed legacy palette anywhere else.
/// Only exception: the Mushaf's own theme (features/quran).
/// Guarded by test/unified_theme_tokens_guard_test.dart.
abstract final class AppTokens {
  // Neutrals: pure black dark, cream/white light. No grey surfaces.
  static const Color black = Color(0xFF000000);
  static const Color white = Color(0xFFFFFFFF);
  static const Color transparent = Color(0x00000000);
  static const Color cream = Color(0xFFFFF6E3);
  static const Color creamLight = Color(0xFFFFF9EC);
  static const Color warmBlack = Color(0xFF201500);
  static const Color inkOnGold = Color(0xFF0F1520);
  static const Color darkSurfaceWarm = Color(0xFF171006);
  static const Color darkCardWarm = Color(0xFF2A1D0B);
  static const Color cardInnerDarkTop = Color(0xFF4A3608);
  static const Color cardInnerDarkMid = Color(0xFF33240E);

  // The ONE metallic gold family (matching the logo). Light-mode text
  // gold is goldOnLight (darker metallic, >=4.5:1 on cream), never brown.
  static const Color goldOnLight = Color(0xFF96690A);
  static const Color goldMetal2 = Color(0xFFAA771C);
  static const Color goldDeep = Color(0xFFB38728);
  static const Color goldMetal1 = Color(0xFFBF953F);
  static const Color goldFrame = Color(0xFFC9A84C);
  static const Color goldFrameSoft = Color(0xFFD9B96A);
  static const Color goldFrameLight = Color(0xFFE2C97E);
  static const Color goldBright = Color(0xFFE9CE85);
  static const Color goldMid = Color(0xFFF0CD7E);
  static const Color goldSoft = Color(0xFFF2D69D);
  static const Color goldCream = Color(0xFFF3E3B3);
  static const Color goldLight = Color(0xFFF7E2A4);
  static const Color goldPaleSoft = Color(0xFFFBF5B7);
  static const Color goldPale = Color(0xFFFCF6BA);
  static const Color goldContainerLight = Color(0xFFF5E6B8);

  // Semantic gold roles: muted/disabled/divider/skeleton/guide stay
  // in the gold family, never grey, blue-grey, brown or beige.
  static const Color mutedOnDark = goldCream;
  static const Color mutedOnLight = goldOnLight;
  static const Color mutedGold = Color(0xFF7D6A45);
  static const Color mutedGoldOnLight = Color(0xFF6B5A3E);
  static const Color disabledOnDark = Color(0xFF8A7A5C);
  static const Color disabledOnLight = Color(0xFF9A865E);
  static const Color dividerGold = goldFrame;
  static const Color skeletonBaseLight = goldContainerLight;
  static const Color skeletonHighlightLight = creamLight;
  static const Color guideBadge = goldDeep;
  static const Color guideIcon = goldOnLight;

  // Meaning-only colours (Salati/accountability/late/delete/warning).
  // Never used as app chrome or category decoration.
  static const Color greenOnTime = Color(0xFF2E7D32);
  static const Color greenBright = Color(0xFF4CAF50);
  static const Color salatiGreenDark = Color(0xFF1B5E20);
  static const Color salatiGreenMid = Color(0xFF256B2A);
  static const Color salatiGreenLight = Color(0xFF81C784);
  static const Color orangeSalati = Color(0xFFD84315);
  static const Color orangeBright = Color(0xFFF57C00);
  static const Color orangeDeep = Color(0xFFBF360C);
  static const Color salatiOrangeDark = Color(0xFF8F2708);
  static const Color salatiOrangeMid = Color(0xFFA62E0A);
  static const Color salatiOrangeLight = Color(0xFFFFAB91);
  static const Color amber700 = Color(0xFFFFA000);
  static const Color redDeep = Color(0xFFC62828);
  static const Color redBright = Color(0xFFE53935);
  static const Color redSoft = Color(0xFFEF5350);
  static const Color redAccent = Color(0xFFFF5252);
  static const Color salatiRedDark = Color(0xFF8E0000);
  static const Color salatiRedMid = Color(0xFFB71C1C);
  static const Color salatiRedLight = Color(0xFFEF9A9A);
  static const Color errorContainerLight = Color(0xFFFCE4E4);
  static const Color errorContainerDark = Color(0xFF330E0C);
  static const Color onErrorContainerDark = Color(0xFFF6C9C6);
  static const Color errorInk = Color(0xFF200404);

  // User-chosen output colours only (share-image text presets and the
  // Quran-video ayah highlight default). These are content the user
  // picks for exported media, never app chrome.
  static const Color sharePresetBlue = Color(0xFF2196F3);
  static const Color sharePresetPurple = Color(0xFF9C27B0);
  static const Color sharePresetYellow = Color(0xFFFFEB3B);
  static const Color videoHighlight = Color(0xFFFFD54F);

  // Alpha variants of the tokens above (scrims, glows, dividers).
  static const Color white10 = Color(0x1AFFFFFF);
  static const Color white24 = Color(0x3DFFFFFF);
  static const Color white30 = Color(0x4DFFFFFF);
  static const Color white54 = Color(0x8AFFFFFF);
  static const Color white60 = Color(0x99FFFFFF);
  static const Color white70 = Color(0xB3FFFFFF);
  static const Color black12 = Color(0x1F000000);
  static const Color black26 = Color(0x42000000);
  static const Color black54 = Color(0x8A000000);
  static const Color black87 = Color(0xDD000000);
  static const Color blackAlpha55 = Color(0x55000000);
  static const Color blackAlpha66 = Color(0x66000000);
  static const Color blackAlpha99 = Color(0x99000000);
  static const Color scrimWarm = Color(0x5912100E);
  static const Color dividerGoldAlpha = Color(0x59B38728);
  static const Color dividerLightAlpha = Color(0x66C9A84C);
  static const Color frameAlpha = Color(0x80C9A84C);
  static const Color frameAlphaStrong = Color(0x99C9A84C);
  static const Color glowGoldAlpha = Color(0x59D9B96A);
  static const Color glowBrightAlpha = Color(0x59E9CE85);
  static const Color glowLightAlpha = Color(0x59F7E2A4);
  static const Color salatiGreenAlpha = Color(0x662E7D32);
  static const Color salatiOrangeAlpha = Color(0x66D84315);
  static const Color errorAlpha = Color(0x66C62828);
  static const Color errorAlphaStrong = Color(0x80C62828);

  /// Metallic gold gradient (headers/buttons): metallic comes from
  /// the gradient stops, never a flat brown-leaning fill.
  static const Gradient metallicGold = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [goldMetal1, goldPale, goldDeep, goldPale, goldMetal2],
  );
}
