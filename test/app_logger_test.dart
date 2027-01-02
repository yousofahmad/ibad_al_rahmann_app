import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  group('AppLogger sensitive-data redaction', () {
    test(
      'redacts emails, bearer tokens, secret fields and URL credentials',
      () {
        const input =
            'account=user@example.com Authorization: Bearer abc.def-123 '
            'standalone=Bearer standalone-xyz '
            'access_token=access-123 refresh_token=refresh-456 '
            'password="hunter two" client_secret=secret-value '
            'https://alice:private-pass@example.com/resource';

        final safe = AppLogger.redactForTesting(input);

        expect(safe, contains('[email redacted]'));
        expect(safe, contains('Bearer [redacted]'));
        expect(safe, contains('access_token=[redacted]'));
        expect(safe, contains('refresh_token=[redacted]'));
        expect(safe, contains('password=[redacted]'));
        expect(safe, contains('client_secret=[redacted]'));
        expect(safe, contains('https://[redacted]@'));
        for (final secret in [
          'user@example.com',
          'abc.def-123',
          'standalone-xyz',
          'access-123',
          'refresh-456',
          'hunter two',
          'secret-value',
          'private-pass',
        ]) {
          expect(safe, isNot(contains(secret)));
        }
      },
    );

    test('redacts location, phone and local paths', () {
      const input =
          'lat=30.0444 lng=31.2357 latitude: 30.1 phone=01012345678 '
          'path=/data/user/0/app.ibad/files/log.txt epoch=1766000000000';
      final safe = AppLogger.redactForTesting(input);
      expect(safe, isNot(contains('30.0444')));
      expect(safe, isNot(contains('31.2357')));
      expect(safe, isNot(contains('01012345678')));
      expect(safe, isNot(contains('/data/user/0')));
      // Timestamps/epochs are diagnostics, not phone numbers.
      expect(safe, contains('1766000000000'));
    });

    test(
      'uses the installed version and build number for diagnostic reports',
      () async {
        PackageInfo.setMockInitialValues(
          appName: 'Ibad',
          packageName: 'app.ibad',
          version: '1.2.0',
          buildNumber: '14',
          buildSignature: '',
        );

        expect(
          await AppLogger.getInstalledVersionLabelForTesting(),
          '1.2.0+14',
        );
      },
    );
  });

  group('AppLogger log rotation on app update', () {
    test('rotates only when a stored version differs', () {
      // First install: nothing stored yet — no rotation, just store.
      expect(
        AppLogger.shouldRotateLog(
          storedVersion: null,
          currentVersion: '1.2.0+14',
        ),
        isFalse,
      );
      // Same version: no rotation.
      expect(
        AppLogger.shouldRotateLog(
          storedVersion: '1.2.0+14',
          currentVersion: '1.2.0+14',
        ),
        isFalse,
      );
      // Updated/rebuilt: rotate (archive the old build's log).
      expect(
        AppLogger.shouldRotateLog(
          storedVersion: '1.2.0+13',
          currentVersion: '1.2.0+14',
        ),
        isTrue,
      );
    });

    test('archive file name carries the old version and the date', () {
      expect(
        AppLogger.archiveFileName(
          '1.2.0+13',
          DateTime(2026, 12, 9, 14, 57, 27),
        ),
        'ibad_app_log_1.2.0+13_2026_12_09_145727.txt',
      );
    });
  });

  group('AppLogger preservation policy', () {
    test('every non-flood line survives, flood becomes counts', () {
      final section = AppLogger.preservedSectionForTesting([
        '[2027-01-02 05:19:00.000] Diagnostics: event=adhan_alarm_fired prayer=Fajr',
        '[2027-01-02 05:19:01.000] Diagnostics: event=alarm_scheduled alarmId=100',
        '[2027-01-02 05:20:00.000] Diagnostics: event=alarm_scheduled alarmId=101',
        '[2027-01-02 05:21:00.000] Diagnostics: event=some_future_event outcome=ok',
        '[2027-01-02 05:22:00.000] Diagnostics: event=drive_sync_failed reason=network',
        '[2027-01-02 05:23:00.000] syncFromSharedPrefs: storedFajr=1',
      ]);
      expect(section, contains('adhan_alarm_fired'));
      expect(section, contains('some_future_event'));
      expect(section, contains('drive_sync_failed'));
      expect(section, contains('flood_summary event=alarm_scheduled count=2'));
      expect(
        section,
        contains('flood_summary event=syncFromSharedPrefs: count=1'),
      );
      expect(section, contains('log_truncation_summary'));
    });

    test('identical important repeats are counted, not dropped', () {
      final section = AppLogger.preservedSectionForTesting([
        '[2027-01-02 05:19:00.000] Diagnostics: event=salati_rescue_at_iqama prayer=Fajr',
        '[2027-01-02 05:19:30.000] Diagnostics: event=salati_rescue_at_iqama prayer=Fajr',
      ]);
      expect(section, contains('[repeated x2 in discarded head]'));
    });

    test('flood classification matches the real flood', () {
      expect(
        AppLogger.isFloodLineForTesting(
          'event=silence_boundary_cancelled alarmId=12000',
        ),
        isTrue,
      );
      expect(
        AppLogger.isFloodLineForTesting('event=adhan_alarm_fired'),
        isFalse,
      );
      expect(
        AppLogger.isFloodLineForTesting('event=alarm_schedule_failed'),
        isFalse,
      );
    });
  });
}
