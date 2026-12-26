import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';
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
          ? AppTokens.cFF2A2118
          : MetallicGold.border,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? AppTokens.goldCream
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
    alignment: Alignment.center,
  );

  static OutlinedButtonThemeData _metallicOutlinedTheme(bool dark) {
    return OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(
          dark ? MetallicGold.frameTextDark : MetallicGold.frameTextLight,
        ),
        backgroundColor: WidgetStatePropertyAll(
          dark ? AppTokens.cFF0B0803 : AppTokens.creamLight,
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
        alignment: Alignment.center,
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
  // outlined bright gold, cream text on black. Switch (preview
  // approved by Yousef, 2026-12-19): metallic-gold track + dark
  // thumb when on, warm-black track + gold thumb when off — never
  // a pale tan thumb on a tan track.
  static ChipThemeData _metallicChipTheme(bool dark) {
    return ChipThemeData(
      backgroundColor: dark ? AppTokens.black : AppTokens.creamLight,
      selectedColor: MetallicGold.brightGold,
      labelStyle: TextStyle(
        color: dark ? MetallicGold.cream : MetallicGold.frameTextLight,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: const TextStyle(
        color: MetallicGold.onGold,
        fontWeight: FontWeight.w800,
      ),
      checkmarkColor: MetallicGold.onGold,
      disabledColor: dark ? AppTokens.black : AppTokens.creamLight,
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
              ? MetallicGold.brightGold
              : (dark ? AppTokens.black : AppTokens.creamLight),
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
        alignment: Alignment.center,
      ),
    );
  }

  static SwitchThemeData _metallicSwitchTheme(bool dark) {
    return SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? (dark ? AppTokens.black : AppTokens.cFFE8DCC0)
            : states.contains(WidgetState.selected)
            ? AppTokens.goldMid
            : (dark ? AppTokens.black : AppTokens.creamLight),
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? (dark ? AppTokens.cFFD9C48F : AppTokens.cFFD9C48F)
            : states.contains(WidgetState.selected)
            ? MetallicGold.onGold
            : AppTokens.goldMid,
      ),
      trackOutlineColor: WidgetStatePropertyAll(
        dark ? AppTokens.goldMid : AppTokens.goldDeep,
      ),
      trackOutlineWidth: const WidgetStatePropertyAll(1.8),
      thumbIcon: WidgetStateProperty.resolveWith(
        (states) => Icon(
          states.contains(WidgetState.selected)
              ? Icons.check_rounded
              : Icons.close_rounded,
          size: 16,
          color: states.contains(WidgetState.selected)
              ? MetallicGold.brightGold
              : MetallicGold.onGold,
        ),
      ),
      overlayColor: WidgetStatePropertyAll(
        MetallicGold.brightGold.withValues(alpha: 0.35),
      ),
      splashRadius: 26,
    );
  }

  static SliderThemeData _metallicSliderTheme(bool dark) {
    return SliderThemeData(
      activeTrackColor: dark
          ? MetallicGold.brightGold
          : MetallicGold.frameTextLight,
      thumbColor: dark ? MetallicGold.brightGold : MetallicGold.frameTextLight,
      inactiveTrackColor: dark ? MetallicGold.warmBlack : AppTokens.goldCream,
      overlayColor: MetallicGold.brightGold.withValues(alpha: 0.22),
      valueIndicatorColor: MetallicGold.border,
      valueIndicatorTextStyle: const TextStyle(
        color: MetallicGold.onGold,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  static CheckboxThemeData _metallicCheckboxTheme(bool dark) {
    return CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? (dark ? AppTokens.cFF241B0E : AppTokens.cFFE8DCC0)
            : states.contains(WidgetState.selected)
            ? (dark ? MetallicGold.border : MetallicGold.frameTextLight)
            : AppTokens.transparent,
      ),
      checkColor: WidgetStatePropertyAll(
        dark ? MetallicGold.onGold : MetallicGold.cream,
      ),
      side: BorderSide(
        color: dark ? MetallicGold.brightGold : MetallicGold.frameTextLight,
        width: 1.4,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    );
  }

  static RadioThemeData _metallicRadioTheme(bool dark) {
    return RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? (dark ? AppTokens.cFF8A7A5C : AppTokens.cFF9A865E)
            : states.contains(WidgetState.selected)
            ? (dark ? MetallicGold.brightGold : AppTokens.goldOnLight)
            : (dark ? MetallicGold.cream : AppTokens.goldOnLight),
      ),
    );
  }

  static IconButtonThemeData _metallicIconButtonTheme(bool dark) {
    return IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? (dark ? AppTokens.cFF8A7A5C : AppTokens.cFF9A865E)
              : (dark ? MetallicGold.brightGold : AppTokens.goldOnLight),
        ),
      ),
    );
  }

  // Date/time pickers (Yousef 2026-12-21): every picker in the app —
  // daily-reminder time included — uses this one gold theme. Light
  // mode previously had NO picker theme at all and several call sites
  // forced a light ColorScheme in their builder, so pickers came up
  // pale/grey in dark mode. Shape carries the luxurious gold frame,
  // shadowColor+elevation the gold glow, selected day / hour-minute
  // filled metallic gold with dark text, today ringed bright gold,
  // and both action buttons centred with clear labels. Call sites
  // must NOT override with a local builder Theme.
  static ButtonStyle _pickerCancelStyle(bool dark) => ButtonStyle(
    foregroundColor: WidgetStatePropertyAll(
      dark ? MetallicGold.cream : MetallicGold.frameTextLight,
    ),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
    ),
    side: WidgetStatePropertyAll(
      BorderSide(
        color: dark ? MetallicGold.brightGold : MetallicGold.border,
        width: 1.5,
      ),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    minimumSize: const WidgetStatePropertyAll(Size(96, 48)),
    alignment: Alignment.center,
  );

  static const _pickerConfirmStyle = ButtonStyle(
    backgroundColor: WidgetStatePropertyAll(MetallicGold.border),
    foregroundColor: WidgetStatePropertyAll(MetallicGold.onGold),
    textStyle: WidgetStatePropertyAll(
      TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
    ),
    side: WidgetStatePropertyAll(
      BorderSide(color: MetallicGold.brightGold, width: 1.5),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
    minimumSize: WidgetStatePropertyAll(Size(96, 48)),
    alignment: Alignment.center,
  );

  static DatePickerThemeData _goldDatePickerTheme(bool dark) {
    final frame = dark ? MetallicGold.brightGold : MetallicGold.border;
    final text = dark ? MetallicGold.cream : AppTokens.warmBlack;
    final muted = dark ? AppTokens.goldCream : AppTokens.goldOnLight;
    return DatePickerThemeData(
      backgroundColor: dark ? AppTokens.black : AppTokens.creamLight,
      elevation: 18,
      shadowColor: MetallicGold.border.withValues(alpha: 0.55),
      surfaceTintColor: AppTokens.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: frame, width: 2),
      ),
      headerBackgroundColor: MetallicGold.border,
      headerForegroundColor: MetallicGold.onGold,
      headerHeadlineStyle: const TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 28,
        height: 1.25,
      ),
      headerHelpStyle: const TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 14,
      ),
      weekdayStyle: TextStyle(
        color: dark ? MetallicGold.brightGold : MetallicGold.frameTextLight,
        fontWeight: FontWeight.w800,
        fontSize: 13,
      ),
      dayStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      dayForegroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.onGold
            : states.contains(WidgetState.disabled)
            ? muted.withValues(alpha: 0.55)
            : text,
      ),
      dayBackgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.border
            : AppTokens.transparent,
      ),
      dayOverlayColor: WidgetStatePropertyAll(
        MetallicGold.brightGold.withValues(alpha: 0.25),
      ),
      dayShape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: frame.withValues(alpha: 0.35)),
        ),
      ),
      todayForegroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.onGold
            : (dark ? MetallicGold.brightGold : MetallicGold.frameTextLight),
      ),
      todayBackgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.border
            : MetallicGold.brightGold.withValues(alpha: dark ? 0.18 : 0.30),
      ),
      todayBorder: BorderSide(color: frame, width: 2),
      yearStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      yearForegroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? MetallicGold.onGold : text,
      ),
      yearBackgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.border
            : AppTokens.transparent,
      ),
      dividerColor: frame.withValues(alpha: 0.5),
      cancelButtonStyle: _pickerCancelStyle(dark),
      confirmButtonStyle: _pickerConfirmStyle,
    );
  }

  static TimePickerThemeData _goldTimePickerTheme(bool dark) {
    final frame = dark ? MetallicGold.brightGold : MetallicGold.border;
    final text = dark ? MetallicGold.cream : AppTokens.warmBlack;
    return TimePickerThemeData(
      backgroundColor: dark ? AppTokens.black : AppTokens.creamLight,
      elevation: 18,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: frame, width: 2),
      ),
      helpTextStyle: TextStyle(
        color: dark ? MetallicGold.brightGold : MetallicGold.frameTextLight,
        fontWeight: FontWeight.w800,
        fontSize: 15,
      ),
      dialBackgroundColor: dark ? MetallicGold.warmBlack : AppTokens.cFFF5E6B8,
      dialHandColor: dark ? MetallicGold.border : MetallicGold.frameTextLight,
      dialTextColor: WidgetStateColor.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? MetallicGold.onGold : text,
      ),
      dialTextStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      entryModeIconColor: dark
          ? MetallicGold.brightGold
          : MetallicGold.frameTextLight,
      hourMinuteColor: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.border
            : (dark ? MetallicGold.warmBlack : AppTokens.cFFF5E6B8),
      ),
      hourMinuteTextColor: WidgetStateColor.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? MetallicGold.onGold : text,
      ),
      hourMinuteTextStyle: const TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 44,
      ),
      hourMinuteShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: frame, width: 1.5),
      ),
      dayPeriodColor: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? MetallicGold.border
            : AppTokens.transparent,
      ),
      dayPeriodTextColor: WidgetStateColor.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? MetallicGold.onGold : text,
      ),
      dayPeriodTextStyle: const TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 15,
      ),
      dayPeriodBorderSide: BorderSide(color: frame, width: 1.5),
      dayPeriodShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      timeSelectorSeparatorColor: WidgetStatePropertyAll(frame),
      cancelButtonStyle: _pickerCancelStyle(dark),
      confirmButtonStyle: _pickerConfirmStyle,
    );
  }

  // Dropdowns + popup menus (Yousef 2026-12-21): one luxurious gold
  // menu everywhere — gold frame, gold glow shadow, centred clear
  // text/icons. DropdownButton menus take their surface from
  // canvasColor, so it is gold-tinted in both modes and call sites
  // must not set a local dropdownColor.
  static PopupMenuThemeData _goldPopupMenuTheme(bool dark) {
    return PopupMenuThemeData(
      color: dark ? AppTokens.black : AppTokens.creamLight,
      elevation: 16,
      shadowColor: MetallicGold.border.withValues(alpha: 0.55),
      surfaceTintColor: AppTokens.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: dark ? MetallicGold.brightGold : MetallicGold.border,
          width: 1.8,
        ),
      ),
      textStyle: TextStyle(
        fontFamily: 'Cairo',
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: dark ? MetallicGold.cream : AppTokens.warmBlack,
      ),
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Cairo',
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: dark ? MetallicGold.cream : AppTokens.warmBlack,
        ),
      ),
      iconColor: dark ? MetallicGold.brightGold : MetallicGold.frameTextLight,
      iconSize: 22,
      position: PopupMenuPosition.under,
    );
  }

  static MenuThemeData _goldMenuTheme(bool dark) {
    return MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(
          dark ? AppTokens.black : AppTokens.creamLight,
        ),
        elevation: const WidgetStatePropertyAll(16),
        shadowColor: WidgetStatePropertyAll(
          MetallicGold.border.withValues(alpha: 0.55),
        ),
        surfaceTintColor: const WidgetStatePropertyAll(AppTokens.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: dark ? MetallicGold.brightGold : MetallicGold.border,
              width: 1.8,
            ),
          ),
        ),
        alignment: AlignmentDirectional.center,
      ),
    );
  }

  static DropdownMenuThemeData _goldDropdownMenuTheme(bool dark) {
    return DropdownMenuThemeData(
      textStyle: TextStyle(
        fontFamily: 'Cairo',
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: dark ? MetallicGold.cream : AppTokens.warmBlack,
      ),
      menuStyle: _goldMenuTheme(dark).style,
    );
  }

  // Standard App Themes (Gold - The Core Identity)
  static final goldLight = ThemeData(
    splashFactory: const SheenSplashFactory(),
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: AppTokens.cFFF8F9FA,
    primaryColor: AppTokens.goldBright,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppTokens.cFFF8F9FA,
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: AppTokens.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
    ),
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppTokens.goldBright,
      brightness: Brightness.light,
      onPrimary: AppTokens.white,
      onSecondary: AppTokens.black,
      // Bright gold family, a step deeper than dark but never dark
      // or orange (Yousef 2026-12-17).
      secondaryContainer: AppTokens.cFFF5E6B8,
      onSecondaryContainer: AppTokens.cFF4A3608,
      tertiaryContainer: AppTokens.cFFF5E6B8,
      onTertiaryContainer: AppTokens.cFF4A3608,
      outline: AppTokens.goldFrame,
      outlineVariant: AppTokens.goldFrame,
    ),
    cardTheme: CardThemeData(
      color: AppTokens.white,
      surfaceTintColor: AppTokens.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppTokens.goldFrame, width: 1.5),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppTokens.white,
      surfaceTintColor: AppTokens.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        side: BorderSide(color: AppTokens.goldFrame, width: 1.5),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppTokens.white,
      surfaceTintColor: AppTokens.transparent,
      modalBackgroundColor: AppTokens.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: AppTokens.goldFrame, width: 1.5),
      ),
    ),
    popupMenuTheme: _goldPopupMenuTheme(false),
    menuTheme: _goldMenuTheme(false),
    dropdownMenuTheme: _goldDropdownMenuTheme(false),
    canvasColor: AppTokens.creamLight,
    navigationBarTheme: const NavigationBarThemeData(
      indicatorColor: AppTokens.cFFF5E6B8,
    ),
    dividerTheme: const DividerThemeData(color: AppTokens.c66C9A84C),
    textTheme: TextTheme(
      headlineLarge: AppStyles.style24u.copyWith(color: AppTokens.black),
      headlineMedium: AppStyles.style22u.copyWith(color: AppTokens.black),
      headlineSmall: AppStyles.style18u.copyWith(color: AppTokens.black),
      bodyLarge: const TextStyle(color: AppTokens.black),
      bodyMedium: const TextStyle(color: AppTokens.black87),
      titleSmall: TextStyle(
        fontFamily: AppConsts.uthmanic,
        fontSize: 24.sp,
        fontWeight: FontWeight.normal,
        color: AppTokens.black,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(style: _metallicPrimaryStyle),
    filledButtonTheme: FilledButtonThemeData(style: _metallicPrimaryStyle),
    outlinedButtonTheme: _metallicOutlinedTheme(false),
    textButtonTheme: const TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(MetallicGold.frameTextLight),
        textStyle: WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    floatingActionButtonTheme: _metallicFabTheme,
    // Unified toast shape (Yousef 2026-12-18): any SnackBar that
    // remains anywhere floats with the gold frame; routine
    // confirmations go through GoldToast.
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppTokens.creamLight,
      contentTextStyle: TextStyle(
        color: AppTokens.cFF4A3608,
        fontWeight: FontWeight.w700,
      ),
      actionTextColor: AppTokens.goldOnLight,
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
    sliderTheme: _metallicSliderTheme(false),
    checkboxTheme: _metallicCheckboxTheme(false),
    radioTheme: _metallicRadioTheme(false),
    iconButtonTheme: _metallicIconButtonTheme(false),
    datePickerTheme: _goldDatePickerTheme(false),
    timePickerTheme: _goldTimePickerTheme(false),
    extensions: const [
      QuranThemeColors(
        paperColorLight: AppTokens.white,
        paperColorDark: AppTokens.black,
      ),
    ],
  );

  static final goldDark = ThemeData(
    splashFactory: const SheenSplashFactory(),
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppTokens.black,
    primaryColor: AppTokens.goldBright,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppTokens.black,
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: AppTokens.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
    ),
    // Pure-black dark surfaces (Yousef, 2026-12-15): every surface /
    // container role is black; separation comes from the gold border
    // and warm-black tonal fills (#171006 containers), never grey
    // or tan fills.
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppTokens.goldBright,
      brightness: Brightness.dark,
      surface: AppTokens.black,
      surfaceDim: AppTokens.black,
      surfaceBright: AppTokens.black,
      surfaceContainerLowest: AppTokens.black,
      surfaceContainerLow: AppTokens.black,
      surfaceContainer: AppTokens.black,
      surfaceContainerHigh: AppTokens.black,
      surfaceContainerHighest: AppTokens.black,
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
      outline: AppTokens.goldBright,
      outlineVariant: AppTokens.cFFD9B96A,
    ),
    // Cards carry the lifted warm inner tone (#171006, brighter per
    // Yousef — not gloomy) inside a bright gold frame; shared
    // GoldCard adds the gradient frame + inner glow where used.
    cardTheme: CardThemeData(
      color: AppTokens.darkSurfaceWarm,
      surfaceTintColor: AppTokens.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppTokens.goldBright, width: 1.5),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppTokens.darkSurfaceWarm,
      surfaceTintColor: AppTokens.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        side: BorderSide(color: AppTokens.goldBright, width: 1.5),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppTokens.black,
      surfaceTintColor: AppTokens.transparent,
      modalBackgroundColor: AppTokens.black,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: AppTokens.goldBright, width: 1.5),
      ),
    ),
    drawerTheme: const DrawerThemeData(
      backgroundColor: AppTokens.black,
      surfaceTintColor: AppTokens.transparent,
    ),
    popupMenuTheme: _goldPopupMenuTheme(true),
    menuTheme: _goldMenuTheme(true),
    dropdownMenuTheme: _goldDropdownMenuTheme(true),
    canvasColor: AppTokens.black,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppTokens.black,
      surfaceTintColor: AppTokens.transparent,
      indicatorColor: AppTokens.cFF0A0703,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? MetallicGold.brightGold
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
      backgroundColor: AppTokens.black,
    ),
    dividerTheme: const DividerThemeData(color: AppTokens.c59D9B96A),
    listTileTheme: const ListTileThemeData(
      tileColor: AppTokens.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      backgroundColor: AppTokens.black,
      collapsedBackgroundColor: AppTokens.black,
    ),
    chipTheme: _metallicChipTheme(true),
    segmentedButtonTheme: _metallicSegmentedTheme(true),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppTokens.black,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTokens.cFFD9B96A),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTokens.cFFD9B96A),
      ),
    ),
    switchTheme: _metallicSwitchTheme(true),
    checkboxTheme: _metallicCheckboxTheme(true),
    radioTheme: _metallicRadioTheme(true),
    iconButtonTheme: _metallicIconButtonTheme(true),
    sliderTheme: _metallicSliderTheme(true),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: MetallicGold.border,
      linearTrackColor: MetallicGold.warmBlack,
      circularTrackColor: MetallicGold.warmBlack,
    ),
    datePickerTheme: _goldDatePickerTheme(true),
    timePickerTheme: _goldTimePickerTheme(true),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppTokens.darkSurfaceWarm,
      contentTextStyle: TextStyle(
        color: MetallicGold.cream,
        fontWeight: FontWeight.w700,
      ),
      actionTextColor: MetallicGold.brightGold,
      behavior: SnackBarBehavior.floating,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: AppTokens.goldBright, width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(style: _metallicPrimaryStyle),
    filledButtonTheme: FilledButtonThemeData(style: _metallicPrimaryStyle),
    outlinedButtonTheme: _metallicOutlinedTheme(true),
    textButtonTheme: const TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(MetallicGold.frameTextDark),
        textStyle: WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    floatingActionButtonTheme: _metallicFabTheme,
    textTheme: TextTheme(
      headlineLarge: AppStyles.style24u.copyWith(color: AppTokens.white),
      headlineMedium: AppStyles.style22u.copyWith(color: AppTokens.white),
      headlineSmall: AppStyles.style18u.copyWith(color: AppTokens.white),
      bodyLarge: const TextStyle(color: AppTokens.white),
      bodyMedium: const TextStyle(color: AppTokens.white70),
      titleSmall: TextStyle(
        fontFamily: AppConsts.uthmanic,
        fontSize: 24.sp,
        fontWeight: FontWeight.normal,
        color: AppTokens.white,
      ),
    ),
    extensions: const [
      QuranThemeColors(
        paperColorLight: AppTokens.white,
        paperColorDark: AppTokens.black,
      ),
    ],
  );

  // ── Mushaf themes (isolated from the app gold theme above) ──────────
  // ONE generator builds the full light+dark ThemeData for every
  // Mushaf colour family (blue/red/cyan/green/custom). The family
  // primary is the vivid accent itself — the same colour as the
  // selection circles (QuranColors.accentBlue 1565C0, accentRed
  // C62828, accentCyan 00838F, accentGreen 2E7D32) — never the
  // near-black AppColors seeds (AppAppTokens.blue 162238 etc.), which the
  // rest of the app still uses and which stay untouched. In dark mode
  // the primary is that accent lightened just enough to read as text
  // on the black scaffold, hue kept (QuranColors.darkAccent); cyan
  // already clears 4.5:1 on black and stays exact.
  //
  // The old special "mushafBlue" dark-blue look is gone: blue is now
  // generated like every other family (light blue + dark blue), with
  // the paper extension kept. Public names are unchanged so existing
  // callers (QuranThemeCubit) keep working.
  static final _mushafBlueTheme = createMushafTheme(QuranColors.accentBlue);
  static final _mushafRedTheme = createMushafTheme(QuranColors.accentRed);
  static final _mushafCyanTheme = createMushafTheme(QuranColors.accentCyan);
  static final _mushafGreenTheme = createMushafTheme(QuranColors.accentGreen);

  static final mushafBlue = _mushafBlueTheme.light;
  static final darkBlue = _mushafBlueTheme.dark;
  static final red = _mushafRedTheme.light;
  static final darkRed = _mushafRedTheme.dark;
  static final cyan = _mushafCyanTheme.light;
  static final darkCyan = _mushafCyanTheme.dark;
  static final green = _mushafGreenTheme.light;
  static final darkGreen = _mushafGreenTheme.dark;

  /// Mushaf-only custom accent theme: the exact user colour, generated
  /// by the same [createMushafTheme] as the preset families.
  static CustomTheme createCustomTheme(Color color) => createMushafTheme(color);

  /// The saved Mushaf theme (family + light/dark) as [ThemeData], for
  /// Mushaf surfaces pushed as routes outside the reader — mistakes
  /// list, personal-Mushaf modes — which otherwise inherit the app
  /// gold theme and rendered white while the Mushaf was dark (Yousef
  /// 2026-12-19). Mirrors QuranThemeCubit's prefs/defaults.
  static ThemeData mushafThemeFromPrefs() {
    String? key;
    String? mode;
    try {
      key = CacheHelper.prefs.getString(CacheKeys.quranSelectedTheme);
      mode = CacheHelper.prefs.getString(CacheKeys.quranThemeMode);
    } catch (_) {}
    final accent = QuranColors.accentFromKey(key);
    final theme = createMushafTheme(accent);
    final dark =
        mode == CacheKeys.darkTheme ||
        (mode != CacheKeys.lightTheme &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark);
    return dark ? theme.dark : theme.light;
  }

  /// The single Mushaf theme generator: full light + dark [ThemeData]
  /// for one accent colour.
  ///
  /// Light pins the exact accent as primary; dark pins its lightened
  /// readable-on-black variant. `onPrimary` is contrast-derived
  /// (white whenever it reads, black only for light custom accents),
  /// and every surface/button/chip/switch/dialog colour is derived
  /// from the accent + brightness so no family falls back to a
  /// seed-derived near-black or an unreadable pairing. Paper colour
  /// itself stays independent (QuranCubit paper prefs +
  /// [QuranColors.paperSurface]/[QuranColors.paperCard] for
  /// paper-derived sheets); the scaffold here is the neutral
  /// light/dark base behind the page.
  static CustomTheme createMushafTheme(Color accent) {
    // A custom pick may carry alpha from the colour picker; theme
    // primaries must be opaque or contrast math stops meaning
    // anything.
    accent = accent.withValues(alpha: 1);
    ThemeData build(Brightness brightness) {
      final dark = brightness == Brightness.dark;
      final primary = dark ? QuranColors.darkAccent(accent) : accent;
      final onPrimary = QuranColors.onAccent(primary);
      final scaffold = dark ? AppTokens.black : QuranColors.paperCream;
      // Dark surfaces are PURE BLACK (Yousef 2026-12-19: Mushaf menus
      // read grey, «رمادي مش اسود» — the old 10–16% family tint over
      // black was the grey). Family identity in dark comes from the
      // primary borders/accents, never a tinted fill. Light keeps a
      // whisper of family tint over white.
      final surface = dark
          ? AppTokens.black
          : Color.lerp(AppTokens.white, primary, 0.04)!;
      final card = dark ? AppTokens.black : AppTokens.white;
      final onSurface = QuranColors.readableOn(surface);
      final onSurfaceVariant = Color.lerp(onSurface, primary, 0.35)!;
      final primaryContainer = dark
          ? AppTokens.black
          : Color.lerp(surface, primary, 0.16)!;
      final onPrimaryContainer = QuranColors.adjustedForText(
        primary,
        primaryContainer,
      );
      // Accent as *text* on the scaffold (text/outlined buttons,
      // labels): adjusted so even cyan-on-light or a pale custom
      // colour stays readable, while filled surfaces keep the exact
      // vivid primary.
      final accentText = QuranColors.adjustedForText(primary, scaffold);
      final outline = Color.lerp(onSurface, surface, 0.55)!;

      final colorScheme = ColorScheme.fromSeed(
        seedColor: accent,
        brightness: brightness,
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: primaryContainer,
        onPrimaryContainer: onPrimaryContainer,
        surface: surface,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        surfaceContainerLowest: dark ? AppTokens.black : AppTokens.white,
        surfaceContainerLow: surface,
        surfaceContainer: card,
        surfaceContainerHigh: card,
        surfaceContainerHighest: card,
        outline: outline,
        outlineVariant: Color.lerp(onSurface, surface, 0.75)!,
      );

      final buttonShape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      );
      final filledStyle = ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? Color.lerp(primary, scaffold, 0.55)
              : primary,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? onSurfaceVariant
              : onPrimary,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
        shape: WidgetStatePropertyAll(buttonShape),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        alignment: Alignment.center,
      );

      return ThemeData(
        splashFactory: const SheenSplashFactory(),
        useMaterial3: true,
        brightness: brightness,
        scaffoldBackgroundColor: scaffold,
        primaryColor: primary,
        colorScheme: colorScheme,
        appBarTheme: AppBarTheme(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          iconTheme: IconThemeData(color: onPrimary),
          actionsIconTheme: IconThemeData(color: onPrimary),
          titleTextStyle: TextStyle(
            fontFamily: 'cairo',
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: onPrimary,
          ),
          scrolledUnderElevation: 0,
          elevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: AppTokens.transparent,
            statusBarIconBrightness: onPrimary == AppTokens.white
                ? Brightness.light
                : Brightness.dark,
            statusBarBrightness: onPrimary == AppTokens.white
                ? Brightness.dark
                : Brightness.light,
          ),
        ),
        iconTheme: IconThemeData(color: onSurface),
        dividerTheme: DividerThemeData(
          color: primary.withValues(alpha: dark ? 0.35 : 0.25),
        ),
        cardTheme: CardThemeData(
          color: card,
          surfaceTintColor: AppTokens.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: primary.withValues(alpha: 0.35)),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: surface,
          surfaceTintColor: AppTokens.transparent,
          titleTextStyle: TextStyle(
            fontFamily: 'cairo',
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: onSurface,
          ),
          contentTextStyle: TextStyle(fontFamily: 'cairo', color: onSurface),
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(24)),
            side: BorderSide(color: primary.withValues(alpha: 0.45)),
          ),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: surface,
          surfaceTintColor: AppTokens.transparent,
          modalBackgroundColor: surface,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            side: BorderSide(color: primary.withValues(alpha: 0.45)),
          ),
        ),
        canvasColor: surface,
        popupMenuTheme: PopupMenuThemeData(
          color: surface,
          elevation: 16,
          shadowColor: primary.withValues(alpha: 0.45),
          surfaceTintColor: AppTokens.transparent,
          textStyle: TextStyle(
            fontFamily: 'cairo',
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: onSurface,
          ),
          iconColor: accentText,
          iconSize: 22,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            side: BorderSide(
              color: primary.withValues(alpha: 0.65),
              width: 1.8,
            ),
          ),
        ),
        menuTheme: MenuThemeData(
          style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(surface),
            elevation: const WidgetStatePropertyAll(16),
            shadowColor: WidgetStatePropertyAll(
              primary.withValues(alpha: 0.45),
            ),
            surfaceTintColor: const WidgetStatePropertyAll(
              AppTokens.transparent,
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: primary.withValues(alpha: 0.65),
                  width: 1.8,
                ),
              ),
            ),
            alignment: AlignmentDirectional.center,
          ),
        ),
        listTileTheme: ListTileThemeData(
          tileColor: AppTokens.transparent,
          textColor: onSurface,
          iconColor: accentText,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(style: filledStyle),
        filledButtonTheme: FilledButtonThemeData(style: filledStyle),
        textButtonTheme: TextButtonThemeData(
          style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? onSurfaceVariant
                  : accentText,
            ),
            textStyle: const WidgetStatePropertyAll(
              TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: ButtonStyle(
            foregroundColor: WidgetStatePropertyAll(accentText),
            backgroundColor: WidgetStatePropertyAll(surface),
            textStyle: const WidgetStatePropertyAll(
              TextStyle(fontWeight: FontWeight.w700),
            ),
            side: WidgetStatePropertyAll(
              BorderSide(color: accentText, width: 1.5),
            ),
            shape: WidgetStatePropertyAll(buttonShape),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
            alignment: Alignment.center,
          ),
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: primary,
          foregroundColor: onPrimary,
        ),
        chipTheme: ChipThemeData(
          backgroundColor: surface,
          selectedColor: primary,
          labelStyle: TextStyle(color: onSurface, fontWeight: FontWeight.w600),
          secondaryLabelStyle: TextStyle(
            color: onPrimary,
            fontWeight: FontWeight.w800,
          ),
          checkmarkColor: onPrimary,
          disabledColor: surface,
          side: BorderSide(color: primary.withValues(alpha: 0.55), width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.selected) ? primary : surface,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.selected) ? onPrimary : onSurface,
            ),
            textStyle: const WidgetStatePropertyAll(
              TextStyle(fontWeight: FontWeight.w700),
            ),
            side: WidgetStatePropertyAll(
              BorderSide(color: primary.withValues(alpha: 0.55), width: 1.2),
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        switchTheme: SwitchThemeData(
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? primary
                : (brightness == Brightness.dark
                      ? AppTokens.darkSurfaceWarm
                      : AppTokens.creamLight),
          ),
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? onPrimary
                : onSurfaceVariant,
          ),
          trackOutlineColor: WidgetStatePropertyAll(
            primary.withValues(alpha: 0.65),
          ),
          trackOutlineWidth: const WidgetStatePropertyAll(1.8),
          thumbIcon: WidgetStateProperty.resolveWith(
            (states) => Icon(
              states.contains(WidgetState.selected)
                  ? Icons.check_rounded
                  : Icons.close_rounded,
              size: 16,
              color: states.contains(WidgetState.selected)
                  ? MetallicGold.brightGold
                  : MetallicGold.onGold,
            ),
          ),
          overlayColor: WidgetStatePropertyAll(
            MetallicGold.border.withValues(alpha: 0.28),
          ),
          splashRadius: 26,
        ),
        sliderTheme: SliderThemeData(
          activeTrackColor: primary,
          thumbColor: primary,
          inactiveTrackColor: primaryContainer,
        ),
        progressIndicatorTheme: ProgressIndicatorThemeData(
          color: primary,
          linearTrackColor: primaryContainer,
          circularTrackColor: primaryContainer,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surface,
          labelStyle: TextStyle(color: onSurfaceVariant),
          hintStyle: TextStyle(color: onSurfaceVariant),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: outline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: outline),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: accentText, width: 1.5),
          ),
        ),
        textTheme: TextTheme(
          headlineLarge: AppStyles.style24u.copyWith(color: onSurface),
          headlineMedium: AppStyles.style22u.copyWith(color: onSurface),
          headlineSmall: AppStyles.style18u.copyWith(color: onSurface),
          displaySmall: AppStyles.style22u.copyWith(color: onSurface),
          titleLarge: TextStyle(
            fontFamily: 'cairo',
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: onSurface,
          ),
          titleMedium: TextStyle(
            fontFamily: 'cairo',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: onSurface,
          ),
          titleSmall: TextStyle(
            fontFamily: AppConsts.uthmanic,
            fontSize: 24.sp,
            fontWeight: FontWeight.normal,
            color: onSurface,
          ),
          bodyLarge: TextStyle(color: onSurface),
          bodyMedium: TextStyle(color: onSurface),
          bodySmall: TextStyle(color: onSurfaceVariant),
          labelLarge: TextStyle(color: onSurface, fontWeight: FontWeight.w700),
          labelMedium: TextStyle(color: onSurfaceVariant),
        ),
        extensions: const [
          QuranThemeColors(
            paperColorLight: AppTokens.white,
            paperColorDark: AppTokens.black,
          ),
        ],
      );
    }

    return CustomTheme(
      light: build(Brightness.light),
      dark: build(Brightness.dark),
    );
  }
}
