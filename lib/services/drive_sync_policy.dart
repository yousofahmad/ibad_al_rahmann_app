import 'dart:io';

/// Pure, dependency-free Drive-sync policy helpers.
///
/// Kept free of Flutter imports so the decision logic (conflict guard,
/// error classification, restore plan) is unit-testable in isolation.
/// [BackupService] imports this file and applies the decisions here.

/// نتيجة مزامنة مفصّلة — بدل true/false اللي ما بتقولش حصل إيه.
enum SyncResult {
  success,
  authFailed,
  noNetwork,
  noBackupFound,
  conflictRemoteNewer,
  cancelled,
  unknownError,
  alreadyRunning,

  /// الجلسة غير متاحة في الخلفية (alarm) — لا يوجد توكن صامت ولا UI.
  /// حالة مميزة عن authFailed: الحل الوحيد فتح التطبيق وإعادة تسجيل الدخول.
  authUnavailableBackground,
}

class SyncOutcome {
  final SyncResult result;
  final String message;
  const SyncOutcome(this.result, this.message);

  bool get isSuccess => result == SyncResult.success;
}

class DriveSyncPolicy {
  const DriveSyncPolicy._();

  /// حارس التعارض: النسخة البعيدة أحدث من آخر مزامنة محلية ناجحة؟
  /// true تعني: لا تكتب فوقها — لازم تنزيل أولًا.
  /// لو أي تاريخ ناقص (أول مزامنة مثلًا)، مفيش تعارض.
  static bool isRemoteNewer({
    required DateTime? remoteModifiedTime,
    required DateTime? lastSyncTime,
  }) {
    return remoteModifiedTime != null &&
        lastSyncTime != null &&
        remoteModifiedTime.isAfter(lastSyncTime);
  }

  /// يصنّف الخطأ: شبكة؟ توكن؟ جلسة خلفية غايبة؟ إلغاء؟ غير معروف؟
  static SyncResult classifySyncError(Object e) {
    final msg = e.toString().toLowerCase();
    // السبب المؤكد من لوج حقيقي (2026-11-29): كل محاولات الخلفية فشلت
    // بـ authentication_unavailable_or_cancelled في أقل من 60ms —
    // الجلسة مش متاحة في الـ background isolate، مش مشكلة نت.
    if (msg.contains('authentication_unavailable')) {
      return SyncResult.authUnavailableBackground;
    }
    if (e is SocketException ||
        msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection failed') ||
        msg.contains('connection reset') ||
        msg.contains('network is down')) {
      return SyncResult.noNetwork;
    }
    if (_isAuthErrorMessage(msg)) return SyncResult.authFailed;
    if (msg.contains('cancel')) return SyncResult.cancelled;
    return SyncResult.unknownError;
  }

  static bool _isAuthErrorMessage(String lowerCaseMessage) {
    return lowerCaseMessage.contains('401') ||
        lowerCaseMessage.contains('403') ||
        lowerCaseMessage.contains('unauthorized') ||
        lowerCaseMessage.contains('unauthenticated') ||
        lowerCaseMessage.contains('permission_denied') ||
        lowerCaseMessage.contains('invalid_grant');
  }

  /// خطة الاستعادة من حقل `exported_categories` في النسخة.
  ///
  /// - ملف جديد فيه الحقل: بنستعيد الأقسام المذكورة فيه بس، وبنمسح
  ///   المحلي من قسم اتصدّر فعلًا بس.
  /// - ملف قديم مفيهوش الحقل (exportedCategories == null): السلوك القديم
  ///   (كل الأقسام)، ما عدا حالة التصدير الانتقائي اللي قايمته فاضية
  ///   (bookmarksListEmpty && preferencesEmpty) — ساعتها ما نمسحش
  ///   العلامات المحلية أبدًا (إصلاح: تصدير انتقائي كان بيمسح الـ bookmarks).
  static RestorePlan planRestore({
    required List<dynamic>? exportedCategories,
    required bool bookmarksListEmpty,
    required bool preferencesEmpty,
  }) {
    final exported = exportedCategories
        ?.map((e) => e.toString())
        .toSet();
    bool includes(String category) =>
        exported == null || exported.contains(category);
    return RestorePlan(
      restorePrefs: includes('prayers') ||
          includes('tracker') ||
          includes('settings'),
      restoreBookmarks: includes('bookmarks'),
      restoreKhatmas: includes('khatmas'),
      skipBookmarksClear: exported == null &&
          bookmarksListEmpty &&
          preferencesEmpty,
    );
  }
}

/// أي أقسام النسخة الاحتياطية تتستعاد، وهل نمسح المحلي قبلها؟
class RestorePlan {
  final bool restorePrefs;
  final bool restoreBookmarks;
  final bool restoreKhatmas;

  /// true تعني: لا تمسح العلامات المحلية (تصدير انتقائي قديم بقايمة فاضية).
  final bool skipBookmarksClear;

  const RestorePlan({
    required this.restorePrefs,
    required this.restoreBookmarks,
    required this.restoreKhatmas,
    required this.skipBookmarksClear,
  });
}
