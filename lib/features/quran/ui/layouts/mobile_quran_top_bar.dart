import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/theme/quran_theme_cubit.dart';

import '../widgets/fehres/quran_surah_list.dart';
import 'mushaf_bars.dart';

/// Phone min-layout top bar. Geometry lives in
/// [QuranTopBarParams.mobile] (exact pre-unification values); the
/// shared row/shell is [QuranTopBarShell]. The surah-list subtree
/// stays here because phone watches [QuranThemeCubit] for its theme
/// (tablet watches ThemeCubit) — unifying that would change provider
/// behaviour, so only the duplicated row is shared.
class MobileQuranTopBar extends StatelessWidget {
  final VoidCallback? onToggleAutoScroll;
  final bool isAutoScrolling;

  const MobileQuranTopBar({
    super.key,
    this.onToggleAutoScroll,
    this.isAutoScrolling = false,
  });

  @override
  Widget build(BuildContext context) {
    return QuranTopBarShell(
      params: QuranTopBarParams.mobile,
      onToggleAutoScroll: onToggleAutoScroll,
      isAutoScrolling: isAutoScrolling,
      surahList: Builder(
        builder: (context) {
          final state = context.watch<QuranThemeCubit>().state;
          return Theme(
            data: state.mode == ThemeMode.dark
                ? state.theme.dark
                : state.theme.light,
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: state.mode == ThemeMode.dark
                    ? Brightness.light
                    : Brightness.dark,
                systemNavigationBarColor: Colors.transparent,
              ),
              child: const QuranSurahList(),
            ),
          );
        },
      ),
    );
  }
}
