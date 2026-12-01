import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/drive_sync_policy.dart';

void main() {
  group('DriveSyncPolicy.isRemoteNewer (conflict guard)', () {
    test('remote newer than last local sync blocks the upload', () {
      expect(
        DriveSyncPolicy.isRemoteNewer(
          remoteModifiedTime: DateTime(2026, 11, 29, 20, 0),
          lastSyncTime: DateTime(2026, 11, 29, 19, 0),
        ),
        isTrue,
      );
    });

    test('remote older than last local sync allows the upload', () {
      expect(
        DriveSyncPolicy.isRemoteNewer(
          remoteModifiedTime: DateTime(2026, 11, 29, 18, 0),
          lastSyncTime: DateTime(2026, 11, 29, 19, 0),
        ),
        isFalse,
      );
    });

    test('equal timestamps do not block the upload', () {
      final t = DateTime(2026, 11, 29, 19, 0);
      expect(
        DriveSyncPolicy.isRemoteNewer(
          remoteModifiedTime: t,
          lastSyncTime: t,
        ),
        isFalse,
      );
    });

    test('missing timestamps mean no conflict (first sync)', () {
      expect(
        DriveSyncPolicy.isRemoteNewer(
          remoteModifiedTime: DateTime(2026, 11, 29, 20, 0),
          lastSyncTime: null,
        ),
        isFalse,
      );
      expect(
        DriveSyncPolicy.isRemoteNewer(
          remoteModifiedTime: null,
          lastSyncTime: DateTime(2026, 11, 29, 19, 0),
        ),
        isFalse,
      );
    });
  });

  group('DriveSyncPolicy.planRestore (exported_categories)', () {
    test('full export restores every section', () {
      final plan = DriveSyncPolicy.planRestore(
        exportedCategories: ['bookmarks', 'khatmas', 'prayers', 'tracker', 'settings'],
        bookmarksListEmpty: false,
        preferencesEmpty: false,
      );
      expect(plan.restorePrefs, isTrue);
      expect(plan.restoreBookmarks, isTrue);
      expect(plan.restoreKhatmas, isTrue);
      expect(plan.skipBookmarksClear, isFalse);
    });

    test('selective settings-only export never touches bookmarks', () {
      final plan = DriveSyncPolicy.planRestore(
        exportedCategories: ['settings'],
        bookmarksListEmpty: true,
        preferencesEmpty: false,
      );
      expect(plan.restorePrefs, isTrue);
      expect(plan.restoreBookmarks, isFalse);
      expect(plan.restoreKhatmas, isFalse);
      expect(plan.skipBookmarksClear, isFalse);
    });

    test('selective bookmarks export restores bookmarks only', () {
      final plan = DriveSyncPolicy.planRestore(
        exportedCategories: ['bookmarks'],
        bookmarksListEmpty: false,
        preferencesEmpty: true,
      );
      expect(plan.restorePrefs, isFalse);
      expect(plan.restoreBookmarks, isTrue);
      expect(plan.restoreKhatmas, isFalse);
    });

    test('legacy file without exported_categories and empty lists '
        'preserves local bookmarks (never wipes them)', () {
      final plan = DriveSyncPolicy.planRestore(
        exportedCategories: null,
        bookmarksListEmpty: true,
        preferencesEmpty: true,
      );
      expect(plan.skipBookmarksClear, isTrue);
    });

    test('legacy file with real content keeps the old restore-all behavior',
        () {
      final plan = DriveSyncPolicy.planRestore(
        exportedCategories: null,
        bookmarksListEmpty: false,
        preferencesEmpty: false,
      );
      expect(plan.restorePrefs, isTrue);
      expect(plan.restoreBookmarks, isTrue);
      expect(plan.restoreKhatmas, isTrue);
      expect(plan.skipBookmarksClear, isFalse);
    });
  });

  group('DriveSyncPolicy.classifySyncError', () {
    test('background authentication_unavailable is its own result', () {
      expect(
        DriveSyncPolicy.classifySyncError(
          Exception('authentication_unavailable_or_cancelled'),
        ),
        SyncResult.authUnavailableBackground,
      );
    });

    test('socket errors are noNetwork', () {
      expect(
        DriveSyncPolicy.classifySyncError(
          const SocketException('failed host lookup'),
        ),
        SyncResult.noNetwork,
      );
      expect(
        DriveSyncPolicy.classifySyncError(
          Exception('Network is unreachable'),
        ),
        SyncResult.noNetwork,
      );
    });

    test('401/403 are authFailed', () {
      expect(
        DriveSyncPolicy.classifySyncError(Exception('HTTP 401 Unauthorized')),
        SyncResult.authFailed,
      );
      expect(
        DriveSyncPolicy.classifySyncError(Exception('invalid_grant')),
        SyncResult.authFailed,
      );
    });

    test('cancellation maps to cancelled, anything else to unknownError', () {
      expect(
        DriveSyncPolicy.classifySyncError(Exception('operation cancelled')),
        SyncResult.cancelled,
      );
      expect(
        DriveSyncPolicy.classifySyncError(Exception('weird boom')),
        SyncResult.unknownError,
      );
    });
  });

  group('saveBackupToDevice write semantics', () {
    test('writeAsBytes with flush overwrites an existing non-empty file', () async {
      // Pins the exact dart:io call the fix relies on: the old code
      // skipped the write when the file already existed and was non-empty,
      // then reported success on the stale file.
      final dir = await Directory.systemTemp.createTemp('drive_policy_test');
      try {
        final file = File('${dir.path}/backup.json');
        await file.writeAsString('{"old":true}');
        expect(await file.length(), greaterThan(0));

        await file.writeAsBytes([123, 34, 110, 101, 119, 34, 58, 116, 114, 117, 101, 125], flush: true);
        expect(await file.readAsString(), '{"new":true}');
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
