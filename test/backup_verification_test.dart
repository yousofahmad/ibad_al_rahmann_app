import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/backup_verification.dart';

void main() {
  group('BackupVerificationSummary.fromPayload', () {
    test('summarizes date, salati records, streak and wird progress', () {
      final summary = BackupVerificationSummary.fromPayload({
        'version': '1.2.0',
        'timestamp': '2026-12-14T10:30:00.000',
        'preferences': {
          'prayer_focus_log_2026-12-13': jsonEncode({
            'الفجر': 'ontime',
            'الظهر': 'ontime',
            'العصر': null,
            'المغرب': false,
            'العشاء': {'status': 'late'},
          }),
          'prayer_focus_log_2026-12-14': jsonEncode({'الفجر': true}),
          'prayer_focus_log_2026-12-12': '{}',
          'prayer_streak_unified': 7,
          // Mirrored khatma pref must not double-count the section entry.
          'khatma_k1': jsonEncode({
            'id': 'k1',
            'name': 'ختمة رمضان',
            'currentWirdIndex': 10,
            'wirds': List.filled(30, {}),
          }),
        },
        'khatmas': {
          'khatma_k1': jsonEncode({
            'id': 'k1',
            'name': 'ختمة رمضان',
            'currentWirdIndex': 10,
            'wirds': List.filled(30, {}),
          }),
          'completed_khatmas_list': jsonEncode([{}, {}]),
          'manual_completed_khatmas_count': 3,
        },
      }, remoteModifiedTime: DateTime(2026, 12, 14, 11));

      expect(summary.backupDate, DateTime(2026, 12, 14, 10, 30));
      expect(summary.remoteModifiedTime, DateTime(2026, 12, 14, 11));
      expect(summary.version, '1.2.0');
      expect(summary.salatiDayCount, 2);
      expect(summary.salatiRecordCount, 4);
      expect(summary.streak, 7);
      expect(summary.khatmas, hasLength(1));
      expect(summary.khatmas.single.name, 'ختمة رمضان');
      expect(summary.khatmas.single.completedWirds, 10);
      expect(summary.khatmas.single.totalWirds, 30);
      expect(summary.khatmas.single.progress, closeTo(1 / 3, 0.001));
      expect(summary.completedKhatmasCount, 5);
    });

    test('falls back to mirrored khatma prefs when section is empty', () {
      final summary = BackupVerificationSummary.fromPayload({
        'preferences': {
          'khatma_k2': jsonEncode({
            'id': 'k2',
            'name': 'ختمة',
            'currentWirdIndex': 99,
            'wirds': List.filled(10, {}),
          }),
          'khatma_alarm_slot_1': 5,
        },
        'khatmas': {},
      });

      expect(summary.khatmas, hasLength(1));
      // Progress is clamped to the total.
      expect(summary.khatmas.single.completedWirds, 10);
      expect(summary.khatmas.single.progress, 1);
    });

    test('tolerates missing/malformed sections without throwing', () {
      final summary = BackupVerificationSummary.fromPayload({
        'preferences': {
          'prayer_focus_log_2026-01-01': 'not json',
          'prayer_focus_log_2026-01-02': '',
        },
        'khatmas': {'khatma_bad': 'not json'},
      });

      expect(summary.backupDate, isNull);
      expect(summary.salatiDayCount, 0);
      expect(summary.salatiRecordCount, 0);
      expect(summary.streak, isNull);
      expect(summary.khatmas, isEmpty);
      expect(summary.completedKhatmasCount, 0);
    });

    test('parsing does not mutate the payload (read-only)', () {
      final payload = <String, dynamic>{
        'timestamp': '2026-12-14T10:30:00.000',
        'preferences': {
          'prayer_focus_log_2026-12-14': jsonEncode({'الفجر': 'ontime'}),
          'prayer_streak_unified': 1,
        },
        'khatmas': <String, dynamic>{},
      };
      final before = jsonEncode(payload);
      BackupVerificationSummary.fromPayload(payload);
      expect(jsonEncode(payload), before);
    });
  });
}
