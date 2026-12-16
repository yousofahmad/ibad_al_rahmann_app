import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'app_styles.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'quran_theme_extension.dart';
import 'custom_theme_model.dart';

import 'package:flutter/services.dart';

class AppThemes {
  // Metallic gold buttons (Laz2a recipe, Yousef approved 2026-12-17,
  // AI_RULES Rule 36). Material button themes cannot carry a
  // gradient, so primary actions use the shared MetallicButton
  // widget; these themes are the flat-gold fallback (#C9A84C, the
  // recipe's frame colour) for any unmigrated/default button so it
  // still reads metallic-family gold, never flat yellow, with dark
  // bold text (contrast ≥4.5:1).
  static final _metallicPrimaryStyle = ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? const Color(0xFF8A7A5C)
          : MetallicGold.border,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? Colors.white70
          : MetallicGold.onGold,
    ),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(fontWeight: FontWeight.w800),
    ),
    side: const WidgetStatePropertyAll(BorderSide(color: MetallicGold.border)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 24, vertical: 12),
    ),
    minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
  );

  static OutlinedButtonThemeData _metallicOutlinedTheme(bool dark) {
    return OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(
          dark ? MetallicGold.frameTextDark : MetallicGold.frameTextLight,
        ),
        backgroundColor: WidgetStatePropertyAll(
          dark ? const Color(0xFF0B0803) : const Color(0xFFFFF9EC),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: MetallicGold.border, width: 1.5),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
      ),
    );
  }

  static const _metallicFabTheme = FloatingActionButtonThemeData(
    backgroundColor: MetallicGold.border,
    foregroundColor: MetallicGold.onGold,
  );

  // Standard App Themes (Gold - The Core Identity)
  static final goldLight = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF8F9FA),
    primaryColor: const Color(0xFFD0A871),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFFF8F9FA),
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
    ),
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFD0A871),
      brightness: Brightness.light,
      onPrimary: Colors.white,
      onSecondary: Colors.black,
      // Bright gold family, a step deeper than dark but never dark
      // or orange (Yousef 2026-12-17).
      secondaryContainer: const Color(0xFFF5E6B8),
      onSecondaryContainer: const Color(0xFF4A3608),
      tertiaryContainer: const Color(0xFFF5E6B8),
      onTertiaryContainer: const Color(0xFF4A3608),
      outline: const Color(0xFFC9A84C),
      outlineVariant: const Color(0xFFC9A84C),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFC9A84C), width: 1.5),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        side: BorderSide(color: Color(0xFFC9A84C), width: 1.5),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Color(0xFFC9A84C), width: 1.5),
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: Color(0xFFC9A84C), width: 1.5),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      indicatorColor: Color(0xFFF5E6B8),
    ),
    dividerTheme: const DividerThemeData(color: Color(0x66C9A84C)),
    textTheme: TextTheme(
      headlineLarge: AppStyles.style24u.copyWith(color: Colors.black),
      headlineMedium: AppStyles.style22u.copyWith(color: Colors.black),
      headlineSmall: AppStyles.style18u.copyWith(color: Colors.black),
      bodyLarge: const TextStyle(color: Colors.black),
      bodyMedium: const TextStyle(color: Colors.black87),
      titleSmall: TextStyle(
        fontFamily: AppConsts.uthmanic,
        fontSize: 24.sp,
        fontWeight: FontWeight.normal,
        color: Colors.black,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(style: _metallicPrimaryStyle),
    filledButtonTheme: FilledButtonThemeData(style: _metallicPrimaryStyle),
    outlinedButtonTheme: _metallicOutlinedTheme(false),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(
          MetallicGold.frameTextLight,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    floatingActionButtonTheme: _metallicFabTheme,
    chipTheme: ChipThemeData(
      selectedColor: MetallicGold.border,
      secondaryLabelStyle: const TextStyle(
        color: MetallicGold.onGold,
        fontWeight: FontWeight.w700,
      ),
      checkmarkColor: MetallicGold.onGold,
      side: const BorderSide(color: MetallicGold.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    extensions: const [
      QuranThemeColors(
        paperColorLight: Colors.white,
        paperColorDark: Colors.black,
      ),
    ],
  );

  static final goldDark = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Colors.black,
    primaryColor: const Color(0xFFD0A871),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.black,
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
    ),
    // Pure-black dark surfaces (Yousef, 2026-12-15): every surface /
    // container role is black; separation comes from the gold border
    // (outlineVariant = primary @35% over black) and gold-tint tonal
    // fills (primary/secondary/tertiary containers), never grey fills.
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFD0A871),
      brightness: Brightness.dark,
      surface: Colors.black,
      surfaceDim: Colors.black,
      surfaceBright: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: Colors.black,
      surfaceContainer: Colors.black,
      surfaceContainerHigh: Colors.black,
      surfaceContainerHighest: Colors.black,
      // Bright metallic-gold family (Yousef 2026-12-17): the old
      // orange-brown containers (#624000) and dark-brown outline
      // (#4A3A1E) are gone. Containers are bright gold with dark
      // text (7.8:1); outline is the frame gradient's mid stop.
      secondaryContainer: const Color(0xFFC9A84C),
      onSecondaryContainer: const Color(0xFF241503),
      tertiaryContainer: const Color(0xFFC9A84C),
      onTertiaryContainer: const Color(0xFF241503),
      outline: const Color(0xFFE9CE85),
      outlineVariant: const Color(0xFFD9B96A),
    ),
    // Cards carry the lifted warm inner tone (#171006, brighter per
    // Yousef — not gloomy) inside a bright gold frame; shared
    // GoldCard adds the gradient frame + inner glow where used.
    cardTheme: CardThemeData(
      color: const Color(0xFF171006),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE9CE85), width: 1.5),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Color(0xFF171006),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        side: BorderSide(color: Color(0xFFE9CE85), width: 1.5),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: Colors.black,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Color(0xFFE9CE85), width: 1.5),
      ),
    ),
    drawerTheme: const DrawerThemeData(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: Color(0xFF171006),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: Color(0xFFE9CE85), width: 1.5),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Color(0xFFC9A84C),
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: Colors.black,
    ),
    dividerTheme: const DividerThemeData(color: Color(0x59D9B96A)),
    listTileTheme: const ListTileThemeData(tileColor: Colors.black),
    expansionTileTheme: const ExpansionTileThemeData(
      backgroundColor: Colors.black,
      collapsedBackgroundColor: Colors.black,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.black,
      selectedColor: MetallicGold.border,
      secondaryLabelStyle: const TextStyle(
        color: MetallicGold.onGold,
        fontWeight: FontWeight.w700,
      ),
      checkmarkColor: MetallicGold.onGold,
      disabledColor: Colors.black,
      side: const BorderSide(color: Color(0xFFD9B96A)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.black,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD9B96A)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD9B96A)),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Color(0xFFC9A84C)
            : Colors.black,
      ),
      trackOutlineColor: WidgetStateProperty.all(const Color(0xFFD9B96A)),
    ),
    sliderTheme: const SliderThemeData(inactiveTrackColor: Color(0xFF7A5E28)),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      linearTrackColor: Color(0xFF7A5E28),
      circularTrackColor: Color(0xFF7A5E28),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFF171006),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: Color(0xFFE9CE85), width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(style: _metallicPrimaryStyle),
    filledButtonTheme: FilledButtonThemeData(style: _metallicPrimaryStyle),
    outlinedButtonTheme: _metallicOutlinedTheme(true),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(
          MetallicGold.frameTextDark,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    floatingActionButtonTheme: _metallicFabTheme,
    textTheme: TextTheme(
      headlineLarge: AppStyles.style24u.copyWith(color: Colors.white),
      headlineMedium: AppStyles.style22u.copyWith(color: Colors.white),
      headlineSmall: AppStyles.style18u.copyWith(color: Colors.white),
      bodyLarge: const TextStyle(color: Colors.white),
      bodyMedium: const TextStyle(color: Colors.white70),
      titleSmall: TextStyle(
        fontFamily: AppConsts.uthmanic,
        fontSize: 24.sp,
        fontWeight: FontWeight.normal,
        color: Colors.white,
      ),
    ),
    extensions: const [
      QuranThemeColors(
        paperColorLight: Colors.white,
        paperColorDark: Colors.black,
      ),
    ],
  );

  // Specialized Mushaf Theme (Blue background, forced visual-darkness for readability)
  static final mushafBlue = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.blue,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.blue,
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
    ),
    primaryColor: AppColors.blue,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.blue,
      secondary: AppColors.darkBlue,
      surface: AppColors.lightBlue,
      onPrimary: AppColors.lightYellow,
      onSecondary: Colors.black,
    ),
    textTheme: TextTheme(
      headlineLarge: AppStyles.style24u.copyWith(color: Colors.white),
      headlineMedium: AppStyles.style22u.copyWith(color: Colors.white),
      headlineSmall: AppStyles.style18u.copyWith(color: Colors.white),
      displaySmall: AppStyles.style22u.copyWith(color: Colors.white),
      titleSmall: TextStyle(
        fontFamily: AppConsts.uthmanic,
        fontSize: 24.sp,
        fontWeight: FontWeight.normal,
        color: Colors.white,
      ),
      bodyMedium: const TextStyle(color: Colors.white),
    ),
    extensions: const [
      QuranThemeColors(
        paperColorLight: Colors.white,
        paperColorDark: Colors.black,
      ),
    ],
  );

  static final darkBlue = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Colors.black,
    primaryColor: AppColors.blue,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.blue,
      brightness: Brightness.dark,
      surface: Colors.black,
    ),
  );

  // Other colors...
  static final red = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF8F9FA),
    primaryColor: AppColors.red,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.red,
      brightness: Brightness.light,
    ),
  );
  static final darkRed = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Colors.black,
    primaryColor: AppColors.red,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.red,
      brightness: Brightness.dark,
      surface: Colors.black,
    ),
  );

  static final cyan = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF8F9FA),
    primaryColor: AppColors.cyan,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.cyan,
      brightness: Brightness.light,
    ),
  );
  static final darkCyan = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Colors.black,
    primaryColor: AppColors.cyan,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.cyan,
      brightness: Brightness.dark,
      surface: Colors.black,
    ),
  );

  static final green = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF8F9FA),
    primaryColor: AppColors.darkGreen,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.darkGreen,
      brightness: Brightness.light,
    ),
  );
  static final darkGreen = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Colors.black,
    primaryColor: AppColors.darkGreen,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.darkGreen,
      brightness: Brightness.dark,
      surface: Colors.black,
    ),
  );

  /// Mushaf-only custom accent theme. The exact user colour stays the
  /// primary, but the foreground placed on it is contrast-derived so
  /// header/button text remains readable for any chosen colour.
  static CustomTheme createCustomTheme(Color color) {
    final onColor = QuranColors.readableOn(color);
    return CustomTheme(
      light: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF8F9FA),
        primaryColor: color,
        colorScheme: ColorScheme.fromSeed(
          seedColor: color,
          brightness: Brightness.light,
          primary: color,
          onPrimary: onColor,
        ),
      ),
      dark: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        primaryColor: color,
        colorScheme: ColorScheme.fromSeed(
          seedColor: color,
          brightness: Brightness.dark,
          surface: Colors.black,
          primary: color,
          onPrimary: onColor,
        ),
      ),
    );
  }
}
