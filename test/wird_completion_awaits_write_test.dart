import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/wird/bloc/khatma_cubit.dart';
import 'package:ibad_al_rahmann/features/wird/data/khatma_model.dart';
import 'package:ibad_al_rahmann/features/wird/data/wird_model.dart';
import 'package:ibad_al_rahmann/features/wird/services/wird_completion_service.dart';
import 'package:ibad_al_rahmann/services/daily_tracker_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// P1-10 (Rule 22): the "الورد التالي" handler must await the completion
/// write before navigating, so the next Wird screen never reads a stale
/// currentWirdIndex. These tests pin the contract that handler relies on:
/// the Future returned by [WirdCompletionService.complete] resolves only
/// after the markWirdDone write is durable and the cubit has advanced.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();

    final tempDir = '/tmp/hive_test_${DateTime.now().millisecondsSinceEpoch}';
    try {
      Hive.init(tempDir);
    } catch (_) {}
    if (!Hive.isBoxOpen('appDataBox')) {
      await Hive.openBox('appDataBox');
    }
  });

  setUp(() async {
    await Hive.box('appDataBox').clear();
    await CacheHelper.prefs.clear();
    // The completion path cancels/reschedules khatma alarms through the
    // native channel. In a widget test an unmocked channel invoke never
    // replies, so the awaited Future never resolves — answer every native
    // call with null, as the existing notification tests do. (On a real
    // device the native side always handles these calls.)
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('app.ibad_al_rahmann/native_notifications'),
          (_) async => null,
        );
  });

  KhatmaModel testKhatma({required int currentWirdIndex}) {
    return KhatmaModel(
      id: 'test_khatma_next',
      name: 'ختمة التجربة',
      wirds: [
        WirdModel(
          wirdIndex: 0,
          startSurahName: 'الفاتحة',
          startAyah: 1,
          endSurahName: 'البقرة',
          endAyah: 141,
          startPage: 1,
          endPage: 20,
          startSuraNumber: 1,
          endSuraNumber: 2,
        ),
        WirdModel(
          wirdIndex: 1,
          startSurahName: 'البقرة',
          startAyah: 142,
          endSurahName: 'آل عمران',
          endAyah: 100,
          startPage: 21,
          endPage: 40,
          startSuraNumber: 2,
          endSuraNumber: 3,
        ),
      ],
      currentWirdIndex: currentWirdIndex,
      notificationType: 'daily',
      startDate: DateTime.now(),
      days: 30,
      enableNotifications: false,
    );
  }

  Future<BuildContext> pumpCubitContext(
    WidgetTester tester,
    KhatmaCubit cubit,
  ) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return captured;
  }

  testWidgets(
    'complete() resolves only after the Wird-done write is durable',
    (tester) async {
      final cubit = KhatmaCubit();
      addTearDown(cubit.close);
      cubit.emit(KhatmaLoaded([testKhatma(currentWirdIndex: 0)]));
      final context = await pumpCubitContext(tester, cubit);

      final key = WirdCompletionService.accountabilityKeyForWird(
        label: '',
        notificationType: 'daily',
        wirdIndex: 0,
      );
      expect(await DailyTrackerService.isWirdDone(key), isFalse);

      // runAsync: complete() writes to Hive (real file I/O), which never
      // resolves inside testWidgets' fake-async zone — run it on the real
      // event loop instead.
      final isFinished = await tester.runAsync(
        () => WirdCompletionService.complete(
          context: context,
          isWirdMode: true,
          khatmaId: 'test_khatma_next',
          wirdIndex: 0,
        ),
      );

      expect(isFinished, isFalse);
      // The write must already be durable when the Future resolves — this
      // is what the fixed "الورد التالي" handler awaits before navigating.
      expect(await DailyTrackerService.isWirdDone(key), isTrue);
      final updated = (cubit.state as KhatmaLoaded).khatmas.first;
      expect(updated.wirds[0].isCompleted, isTrue);
      expect(updated.currentWirdIndex, 1);
    },
  );

  testWidgets('completing the last Wird returns isFinished=true', (
    tester,
  ) async {
    final cubit = KhatmaCubit();
    addTearDown(cubit.close);
    cubit.emit(KhatmaLoaded([testKhatma(currentWirdIndex: 1)]));
    final context = await pumpCubitContext(tester, cubit);

    // runAsync: see above — the completion path does real Hive file I/O.
    final isFinished = await tester.runAsync(
      () => WirdCompletionService.complete(
        context: context,
        isWirdMode: true,
        khatmaId: 'test_khatma_next',
        wirdIndex: 1,
      ),
    );

    // The fixed "الورد التالي" handler uses this to show the khatma
    // celebration instead of navigating to a next Wird that no longer exists.
    expect(isFinished, isTrue);
    final key = WirdCompletionService.accountabilityKeyForWird(
      label: '',
      notificationType: 'daily',
      wirdIndex: 1,
    );
    expect(await DailyTrackerService.isWirdDone(key), isTrue);
  });
}
