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
}
