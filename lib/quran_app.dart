import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/screens/splash_screen.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:ibad_al_rahmann/main.dart'; // Import to access global keys

import 'package:ibad_al_rahmann/screens/home_screen.dart';
import 'package:ibad_al_rahmann/screens/hijri_confirmation_screen.dart';
import 'package:ibad_al_rahmann/services/app_route_observer.dart';
import 'package:ibad_al_rahmann/core/widgets/system_navigation_inset.dart';

class QuranApp extends StatelessWidget {
  const QuranApp({super.key, required this.showCustomSplash});
  final bool showCustomSplash;

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(392.72, 800.72),
      minTextAdapt: true,
      splitScreenMode: false,
      builder: (context, child) {
        return BlocBuilder<ThemeCubit, ThemeState>(
          builder: (context, state) {
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              scaffoldMessengerKey: scaffoldMessengerKey, // Use global key
              navigatorKey: navigatorKey,
              navigatorObservers: [appRouteObserver, resumeRouteObserver],
              title: 'القرآن الكريم',
              theme: state.theme.light,
              darkTheme: state.theme.dark,
              themeMode: state.mode,
              locale: const Locale('ar'),
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('ar')],
              builder: (context, child) => SystemNavigationInset(
                child: child ?? const SizedBox.shrink(),
              ),
              home: showCustomSplash
                  ? const SplashScreen()
                  : const HomeScreen(),
              routes: {
                '/hijri_confirmation': (context) =>
                    const HijriConfirmationScreen(),
              },
            );
          },
        );
      },
    );
  }
}
