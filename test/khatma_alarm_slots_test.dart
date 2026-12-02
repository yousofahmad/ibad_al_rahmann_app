import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// P3-9: Khatma alarm IDs come from a persistent per-khatma slot, not a
/// pure hash — two khatmas must never share alarm IDs, and the 80-id
/// cancel sweep of one slot must never touch the next slot's alarms.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('khatmaIdBaseForSlot', () {
    test('slot 0 starts the wird range at 100000', () {
      expect(NotificationService.khatmaIdBaseForSlot(0), 100000);
    });

    test('slots are 80 wide and never overlap', () {
      for (var slot = 0; slot < 100; slot++) {
        final base = NotificationService.khatmaIdBaseForSlot(slot);
        expect(base, 100000 + slot * 80);
        // The 80-id cancel sweep of this slot ends before the next slot.
        expect(base + 79, lessThan(NotificationService.khatmaIdBaseForSlot(slot + 1)));
        // The live span (daily 0..2, prayer 0..24) fits inside the slot.
        expect(base + 24, lessThan(NotificationService.khatmaIdBaseForSlot(slot + 1)));
      }
    });

    test('the last slot stays inside the wird range (< 600000)', () {
      expect(NotificationService.khatmaIdBaseForSlot(6249) + 79, lessThan(600000));
    });
  });

  group('khatmaIdBaseFor allocation', () {
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    test('first khatma gets slot 0 and keeps it', () async {
      final first = await NotificationService.khatmaIdBaseFor('abc', prefs);
      expect(first, 100000);
      final again = await NotificationService.khatmaIdBaseFor('abc', prefs);
      expect(again, first);
      expect(prefs.getInt('khatma_alarm_slot_next'), 1);
    });

    test('each new khatma gets the next slot', () async {
      final a = await NotificationService.khatmaIdBaseFor('khatma-one', prefs);
      final b = await NotificationService.khatmaIdBaseFor('khatma-two', prefs);
      final c = await NotificationService.khatmaIdBaseFor('khatma-three', prefs);
      expect(a, 100000);
      expect(b, 100080);
      expect(c, 100160);
      expect(prefs.getInt('khatma_alarm_slot_next'), 3);
    });

    test('exhausted slot space falls back to the legacy hash base', () async {
      await prefs.setInt('khatma_alarm_slot_next', 6250);
      final base = await NotificationService.khatmaIdBaseFor('abc', prefs);
      // Mirrors NotificationService._javaStringHashCode (Java String hash).
      var h = 0;
      for (var i = 0; i < 'abc'.length; i++) {
        h = (31 * h + 'abc'.codeUnitAt(i)) & 0xFFFFFFFF;
        if (h > 0x7FFFFFFF) h -= 0x100000000;
      }
      expect(base, 100000 + (h.abs() % 40000) * 10);
      // No slot was consumed by the fallback.
      expect(prefs.getInt('khatma_alarm_slot_next'), 6250);
    });
  });
}
