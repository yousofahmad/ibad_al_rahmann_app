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
      EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
    minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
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
          EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
      ),
    );
  }

  static const _metallicFabTheme = FloatingActionButtonThemeData(
    backgroundColor: MetallicGold.border,
    foregroundColor: MetallicGold.onGold,
  );

  // Chip/segmented/switch system (Yousef 2026-12-17): selected =
  // metallic gold (MetallicChip/MetallicSegmentedButton carry the
  // true gradient; these Material themes are the flat bright-gold
  // fallback for any unmigrated control) + dark text; unselected =
  // outlined bright gold, cream text on black. Switch: gold track
  // + dark thumb when on, warm-black track + cream thumb when off
  // — never a tan thumb on a tan track.
  static ChipThemeData _metallicChipTheme(bool dark) {
    return ChipThemeData(
      backgroundColor: dark ? Colors.black : const Color(0xFFFFF9EC),
      selectedColor: MetallicGold.border,
      labelStyle: TextStyle(
        color: dark ? MetallicGold.cream : MetallicGold.frameTextLight,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: const TextStyle(
        color: MetallicGold.onGold,
        fontWeight: FontWeight.w800,
      ),
      checkmarkColor: MetallicGold.onGold,
      disabledColor: dark ? Colors.black : const Color(0xFFFFF9EC),
      side: BorderSide(
        color: dark ? MetallicGold.brightGold : MetallicGold.border,
        width: 1.2,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }

  static SegmentedButtonThemeData _metallicSegmentedTheme(bool dark) {
    return SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? MetallicGold.border
              : (dark ? Colors.black : const Color(0xFFFFF9EC)),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? MetallicGold.onGold
              : (dark ? MetallicGold.cream : MetallicGold.frameTextLight),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
        side: WidgetStatePropertyAll(
          BorderSide(
            color: dark ? MetallicGold.brightGold : MetallicGold.border,
            width: 1.2,
          ),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
      ),
    );
  }

  static SwitchThemeData _metallicSwitchTheme(bool dark) {
    return SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.border
            : (dark ? MetallicGold.warmBlack : const Color(0xFFFFF9EC)),
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.onGold
            : (dark ? MetallicGold.cream : MetallicGold.frameTextLight),
      ),
      trackOutlineColor: WidgetStatePropertyAll(
        dark ? MetallicGold.brightGold : MetallicGold.border,
      ),
      trackOutlineWidth: const WidgetStatePropertyAll(1.2),
    );
  }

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
    // Unified toast shape (Yousef 2026-12-18): any SnackBar that
    // remains anywhere floats with the gold frame; routine
    // confirmations go through GoldToast.
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFFFFF9EC),
      contentTextStyle: TextStyle(
        color: Color(0xFF4A3608),
        fontWeight: FontWeight.w700,
      ),
      actionTextColor: Color(0xFF7A5514),
      behavior: SnackBarBehavior.floating,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: MetallicGold.border, width: 1.5),
      ),
    ),
    chipTheme: _metallicChipTheme(false),
    segmentedButtonTheme: _metallicSegmentedTheme(false),
    switchTheme: _metallicSwitchTheme(false),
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
    // and warm-black tonal fills (#171006 containers), never grey
    // or tan fills.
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
      // Containers are warm black #171006 with cream text (Yousef
      // 2026-12-17): seed-derived tan/brown containers and flat
      // bright-gold secondary/tertiary containers both read as
      // flat tan fills wherever M3 used them (selected chips,
      // tonal circles, nav indicator). Selected states get the
      // metallic gradient from MetallicChip/MetallicSegmentedButton
      // instead; primary is the recipe's bright frame gold with
      // dark text, never the tan seed tone.
      primary: MetallicGold.border,
      onPrimary: MetallicGold.onGold,
      secondary: MetallicGold.brightGold,
      onSecondary: MetallicGold.onGold,
      primaryContainer: MetallicGold.warmBlack,
      onPrimaryContainer: MetallicGold.cream,
      secondaryContainer: MetallicGold.warmBlack,
      onSecondaryContainer: MetallicGold.cream,
      tertiaryContainer: MetallicGold.warmBlack,
      onTertiaryContainer: MetallicGold.cream,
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
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      indicatorColor: MetallicGold.border,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? MetallicGold.onGold
              : MetallicGold.cream.withValues(alpha: 0.75),
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? MetallicGold.brightGold
              : MetallicGold.cream.withValues(alpha: 0.75),
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
        ),
      ),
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
    chipTheme: _metallicChipTheme(true),
    segmentedButtonTheme: _metallicSegmentedTheme(true),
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
    switchTheme: _metallicSwitchTheme(true),
    sliderTheme: const SliderThemeData(
      activeTrackColor: MetallicGold.border,
      thumbColor: MetallicGold.border,
      inactiveTrackColor: MetallicGold.warmBlack,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: MetallicGold.border,
      linearTrackColor: MetallicGold.warmBlack,
      circularTrackColor: MetallicGold.warmBlack,
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: Color(0xFF171006),
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: MetallicGold.border,
      headerForegroundColor: MetallicGold.onGold,
    ),
    timePickerTheme: const TimePickerThemeData(
      backgroundColor: Color(0xFF171006),
      dialHandColor: MetallicGold.border,
      hourMinuteColor: MetallicGold.warmBlack,
      hourMinuteTextColor: MetallicGold.cream,
      dayPeriodColor: MetallicGold.border,
      dayPeriodTextColor: MetallicGold.onGold,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFF171006),
      contentTextStyle: TextStyle(
        color: MetallicGold.cream,
        fontWeight: FontWeight.w700,
      ),
      actionTextColor: MetallicGold.brightGold,
      behavior: SnackBarBehavior.floating,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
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
