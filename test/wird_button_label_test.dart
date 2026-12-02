import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/wird/services/wird_opened.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  setUp(() async {
    await CacheHelper.prefs.clear();
  });

  group('wirdButtonLabel (D3 / Rule 11)', () {
    test('never opened, page 1 -> "اقرأ الورد"', () {
      expect(
        wirdButtonLabel(opened: false, savedPage: 0),
        'اقرأ الورد',
      );
    });

    test('opened but still on page 1 -> "أكمل القراءة"', () {
      // The D3 decision: opening the Wird and staying on the first page
      // still flips the button — the opened flag, not the saved page.
      expect(
        wirdButtonLabel(opened: true, savedPage: 0),
        'أكمل القراءة',
      );
    });

    test('never opened but already past page 1 -> "أكمل القراءة" (fallback)',
        () {
      expect(
        wirdButtonLabel(opened: false, savedPage: 3),
        'أكمل القراءة',
      );
    });

    test('opened and past page 1 -> "أكمل القراءة"', () {
      expect(
        wirdButtonLabel(opened: true, savedPage: 5),
        'أكمل القراءة',
      );
    });
  });

  group('wirdOpenedKey', () {
    test('key is per khatma and per wird', () {
      expect(wirdOpenedKey('k1', 0), 'wird_opened_k1_0');
      expect(wirdOpenedKey('k1', 1), 'wird_opened_k1_1');
      expect(wirdOpenedKey('k2', 0), 'wird_opened_k2_0');
    });
  });

  group('markWirdOpened / isWirdOpened / clearWirdOpened', () {
    test('flag starts unset, is set on open, and is per-wird', () async {
      expect(isWirdOpened('k1', 0), isFalse);

      await markWirdOpened('k1', 0);

      expect(isWirdOpened('k1', 0), isTrue);
      // Opening wird 0 must not flip the button for wird 1.
      expect(isWirdOpened('k1', 1), isFalse);
      expect(isWirdOpened('k2', 0), isFalse);
    });

    test('clearing the flag returns the button to "اقرأ الورد"', () async {
      await markWirdOpened('k1', 0);
      expect(isWirdOpened('k1', 0), isTrue);

      await clearWirdOpened('k1', 0);

      expect(isWirdOpened('k1', 0), isFalse);
      expect(
        wirdButtonLabel(opened: isWirdOpened('k1', 0), savedPage: 0),
        'اقرأ الورد',
      );
    });
  });
}
