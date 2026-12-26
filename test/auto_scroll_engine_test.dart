import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/auto_scroll_control_overlay.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/auto_scroll_engine.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/auto_scroll_speed_estimate.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/mushaf_cutout_safe_area.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AutoScrollSpeed', () {
    test('range is a page every 3 to 90 seconds, log slider', () {
      expect(AutoScrollSpeed.sliderForSeconds(90), 0);
      expect(AutoScrollSpeed.sliderForSeconds(3), 1);
      expect(AutoScrollSpeed.secondsForSlider(0), closeTo(90, 0.01));
      expect(AutoScrollSpeed.secondsForSlider(1), closeTo(3, 0.01));
      // Log scale: middle of the slider is the geometric mean.
      expect(AutoScrollSpeed.secondsForSlider(0.5), closeTo(16.43, 0.1));
      expect(AutoScrollSpeed.clampSeconds(500), 90);
      expect(AutoScrollSpeed.clampSeconds(1), 3);
    });

    test('step buttons move by a fixed ratio and clamp', () {
      expect(AutoScrollSpeed.stepped(45, faster: true), closeTo(36, 0.01));
      expect(AutoScrollSpeed.stepped(45, faster: false), closeTo(56.25, 0.01));
      expect(AutoScrollSpeed.stepped(90, faster: false), 90);
      expect(AutoScrollSpeed.stepped(3, faster: true), 3);
    });

    test('Arabic estimate', () {
      expect(
        formatAutoScrollEstimate(secondsPerPage: 45),
        '≈ صفحة كل ٤٥ ثانية',
      );
      expect(formatAutoScrollEstimate(secondsPerPage: 60), '≈ صفحة كل دقيقة');
      expect(
        formatAutoScrollEstimate(secondsPerPage: 90),
        '≈ صفحة كل دقيقة و٣٠ ثانية',
      );
    });
  });

  group('page extent and cutout rule', () {
    test('portrait fills full height, landscape fills full width', () {
      expect(autoScrollPageExtent(const Size(390, 800)), 800);
      expect(autoScrollPageExtent(const Size(800, 390)), 800 * 1.85);
    });

    test('landscape insets by physical view padding, portrait none', () {
      const landscape = MediaQueryData(
        size: Size(800, 390),
        viewPadding: EdgeInsets.only(left: 48, right: 24),
      );
      expect(
        MushafCutoutSafeArea.insetsFor(landscape),
        const EdgeInsets.only(left: 48, right: 24),
      );
      const portrait = MediaQueryData(
        size: Size(390, 800),
        viewPadding: EdgeInsets.only(top: 48),
      );
      expect(MushafCutoutSafeArea.insetsFor(portrait), EdgeInsets.zero);
    });
  });

  testWidgets('control bar renders and preview is captured', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // QuranCubit init reaches getApplicationDocumentsDirectory;
    // without this mock the channel never answers in tests.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => '/tmp',
        );
    await CacheHelper.init();
    final cubit = QuranCubit(QuranRepo(tablet: true));
    final finishedCubit = QuranCubit(QuranRepo(tablet: true));
    cubit.toggleAutoScroll();
    cubit.setAutoScrollPaused(true);
    finishedCubit.toggleAutoScroll();
    finishedCubit.setAutoScrollFinished(true);

    final loader = FontLoader('cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await loader.load();
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await iconLoader.load();

    final boundaryKey = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(430, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'cairo',
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF96690A)),
        ),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: BlocProvider<QuranCubit>.value(
            value: cubit,
            child: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: const Color(0xFFFFF9E5),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'شريط التمرير التلقائي الموحد',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF3E2723),
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 18),
                    AutoScrollControlOverlay(
                      paperColor: const Color(0xFFFFF9E5),
                      currentPage: 12,
                      totalPages: 20,
                      progress: ValueNotifier(0.6),
                      onPlay: () {},
                      onPause: () {},
                      onStop: () {},
                      onRestart: () {},
                    ),
                    const SizedBox(height: 28),
                    const Text(
                      'عند آخر صفحة في الورد',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF3E2723),
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 18),
                    BlocProvider<QuranCubit>.value(
                      value: finishedCubit,
                      child: AutoScrollControlOverlay(
                        paperColor: const Color(0xFFFFF9E5),
                        currentPage: 20,
                        totalPages: 20,
                        progress: ValueNotifier(1),
                        onPlay: () {},
                        onPause: () {},
                        onStop: () {},
                        onRestart: () {},
                        onCompletion: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('≈ صفحة كل ٤٥ ثانية'), findsWidgets);
    expect(find.text('وصلت لآخر صفحة'), findsOneWidget);
    expect(find.text('أتممت القراءة'), findsOneWidget);

    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      return image.toByteData(format: ui.ImageByteFormat.png);
    });
    final dir = Directory(
      '${Platform.environment['HOME']}/workspace/ibad-gold-images',
    );
    if (dir.existsSync() && bytes != null) {
      File(
        '${dir.path}/auto_scroll_bar_preview.png',
      ).writeAsBytesSync(bytes.buffer.asUint8List());
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
