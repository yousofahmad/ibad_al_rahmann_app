import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';

import '../widgets/fehres/quran_surah_list.dart';
import 'mushaf_bars.dart';

/// Tablet min-layout top bar. Geometry lives in
/// [QuranTopBarParams.tablet] (exact pre-unification values); the
/// shared row/shell is [QuranTopBarShell]. The surah-list subtree
/// stays here because tablet watches [ThemeCubit] for its theme
/// (phone watches QuranThemeCubit) — unifying that would change
/// provider behaviour, so only the duplicated row is shared.
class TabletQuranTopBar extends StatelessWidget {
  const TabletQuranTopBar({super.key});

  @override
  Widget build(BuildContext context) {
    final isAutoScrolling = context.select(
      (QuranCubit cubit) => cubit.state.isAutoScrolling,
    );
    return QuranTopBarShell(
      params: QuranTopBarParams.tablet,
      isAutoScrolling: isAutoScrolling,
      onToggleAutoScroll: () => context.read<QuranCubit>().toggleAutoScroll(),
      surahList: Builder(
        builder: (context) {
          final state = context.watch<ThemeCubit>().state;
          return Theme(
            data: state.mode == ThemeMode.dark
                ? state.theme.dark
                : state.theme.light,
            child: const QuranSurahList(),
          );
        },
      ),
    );
  }
}
