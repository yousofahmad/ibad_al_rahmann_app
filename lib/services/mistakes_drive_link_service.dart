import 'dart:async';
import 'dart:convert';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/backup_service.dart';
import 'package:ibad_al_rahmann/services/mistakes_share_service.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';

/// ربط المعلم والطالب بملف درايف ثابت (المرحلة الثانية، يوسف 2026-12-17):
/// ملف JSON واحد لكل طالب في درايف المعلم، لينكه ثابت لا يتغير،
/// والطرف الثاني يلصق اللينك مرة واحدة فقط ليربط. بعدها:
/// - أي تعديل أخطاء يُرفع تلقائيًا على نفس الملف (نفس الـ fileId).
/// - عند فتح المصحف الشخصي تُنزَّل آخر نسخة وتُدمج (لا مسح أبدًا).
///
/// الصلاحية: الملف ينشئه حساب ويحرّره حساب آخر عبر اللينك، وصلاحية
/// `drive.file` لا تصل لملف أنشأه حساب آخر، لذا تُطلب صلاحية Drive
/// الأوسع وقت الربط فقط وبشرح عربي واضح في الواجهة. الملف نفسه
/// بصلاحية «أي شخص معه اللينك يستطيع التعديل» — من يملك اللينك يملك
/// الوصول، والمعلم يستطيع إلغاءها من فك الربط.
class MistakesDriveLinkService {
  static const String prefsKey = 'mistakes_drive_links_v1';
  static const String appVersion = '1.2.0';

  /// مصنع عميل قابل للحقن في الاختبارات.
  static Future<MistakesDriveClient> Function({required bool prompt})?
  clientFactoryOverride;

  static Future<MistakesDriveClient> _client({required bool prompt}) async {
    final override = clientFactoryOverride;
    if (override != null) return override(prompt: prompt);
    final headers = await BackupService.driveLinkAuthHeaders(prompt: prompt);
    if (headers == null || headers.isEmpty) {
      throw const MistakesDriveException(
        'لم تُمنح صلاحية الوصول إلى درايف. الربط يحتاج هذه الصلاحية '
        'لإنشاء ملف الأخطاء ومشاركته — حاول مرة أخرى ووافق عليها.',
      );
    }
    return _GoogleDriveMistakesClient(headers);
  }

  // ── تحليل اللينك ────────────────────────────────────────────────────

  /// استخراج معرّف الملف من لينك درايف بأشكاله الشائعة، أو من المعرّف
  /// نفسه لو لُصق وحده. يرجع null لو النص لا يحمل معرّفًا صالحًا.
  static String? parseDriveFileId(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    final idPattern = RegExp(r'^[A-Za-z0-9_-]{10,}$');
    if (idPattern.hasMatch(text)) return text;
    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    final fromQuery = uri.queryParameters['id'];
    if (fromQuery != null && idPattern.hasMatch(fromQuery)) return fromQuery;
    final segments = uri.pathSegments;
    for (var i = 0; i + 1 < segments.length; i++) {
      if (segments[i] == 'd' && idPattern.hasMatch(segments[i + 1])) {
        return segments[i + 1];
      }
    }
    return null;
  }

  static String shareLinkFor(String fileId) =>
      'https://drive.google.com/file/d/$fileId/view?usp=sharing';

  // ── الارتباطات المحفوظة ─────────────────────────────────────────────

  static List<MistakesDriveBinding> bindings() {
    try {
      final raw = CacheHelper.prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        AppLogger.logEvent('MistakesDrive', 'bindings_load_skipped', {
          'reason': 'malformed_bindings',
        });
        return [];
      }
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(MistakesDriveBinding.fromJson)
          .whereType<MistakesDriveBinding>()
          .toList();
    } catch (e, stack) {
      AppLogger.logFailure('MistakesDrive', 'bindings_load_failed', e, stack);
      return [];
    }
  }

  static Future<void> _saveBindings(List<MistakesDriveBinding> bindings) async {
    await CacheHelper.prefs.setString(
      prefsKey,
      jsonEncode(bindings.map((b) => b.toJson()).toList()),
    );
  }

  static Future<void> _upsertBinding(MistakesDriveBinding binding) async {
    final all = bindings()
      ..removeWhere(
        (b) =>
            b.fileId == binding.fileId ||
            (b.scope == binding.scope && b.studentId == binding.studentId),
      )
      ..add(binding);
    await _saveBindings(all);
  }

  static String _exportJsonFor(MistakesDriveBinding binding) {
    return MistakesShareService.buildExportJson(
      mistakes: MistakesShareService.mistakesForTarget(
        scope: binding.scope,
        studentId: binding.studentId,
      ),
      studentName: binding.studentName,
      scope: binding.scope,
      appVersion: appVersion,
    );
  }

  // ── إنشاء الربط (المعلم) ────────────────────────────────────────────

  /// إنشاء ملف الأخطاء في درايف المستخدم الحالي ومشاركته بلينك ثابت.
  static Future<MistakesDriveBinding> createLink({
    required MistakeScope scope,
    String? studentId,
    required String studentName,
  }) async {
    final client = await _client(prompt: true);
    try {
      final draft = MistakesDriveBinding(
        fileId: '',
        scope: scope,
        studentId: studentId,
        studentName: studentName,
        isOwner: true,
      );
      final fileId = await client.createFile(
        name: 'ibad-mistakes-$studentName.json',
        content: _exportJsonFor(draft),
      );
      await client.makeAnyoneEditor(fileId);
      final binding = draft.copyWith(
        fileId: fileId,
        lastSyncAt: DateTime.now(),
      );
      await _upsertBinding(binding);
      startAutoUpload();
      return binding;
    } finally {
      client.close();
    }
  }

  // ── الانضمام بلينك (الطرف الثاني، مرة واحدة) ────────────────────────

  static Future<({MistakesDriveBinding binding, MistakesMergeResult merge})>
  joinLink({
    required String link,
    required MistakeScope scope,
    String? studentId,
    required String studentName,
  }) async {
    final fileId = parseDriveFileId(link);
    if (fileId == null) {
      throw const MistakesDriveException(
        'هذا اللينك ليس لينك ملف درايف صالحًا. انسخ اللينك كاملًا كما وصلك.',
      );
    }
    final binding = MistakesDriveBinding(
      fileId: fileId,
      scope: scope,
      studentId: studentId,
      studentName: studentName,
      isOwner: false,
    );
    final merge = await _syncBinding(binding, prompt: true);
    final saved = binding.copyWith(lastSyncAt: DateTime.now());
    await _upsertBinding(saved);
    startAutoUpload();
    return (binding: saved, merge: merge);
  }

  // ── المزامنة ────────────────────────────────────────────────────────

  /// تنزيل آخر نسخة ودمجها (لا مسح)، ثم رفع الاتحاد على نفس الملف
  /// حتى يتقارب الطرفان. محتوى تالف/غريب يُرفض قبل أي كتابة محلية.
  static Future<MistakesMergeResult> _syncBinding(
    MistakesDriveBinding binding, {
    required bool prompt,
  }) async {
    final client = await _client(prompt: prompt);
    try {
      final content = await client.download(binding.fileId);
      if (utf8.encode(content).length > MistakesShareService.maxFileBytes) {
        throw const MistakesDriveException(
          'ملف الأخطاء على درايف كبير جدًا ولا يمكن مزامنته.',
        );
      }
      final parsed = MistakesShareService.parseAndValidate(content);
      _suppressAutoUpload = true;
      final MistakesMergeResult merge;
      try {
        merge = await MistakesShareService.mergeInto(
          file: parsed,
          targetScope: binding.scope,
          targetStudentId: binding.studentId,
        );
      } finally {
        _suppressAutoUpload = false;
      }
      await client.upload(binding.fileId, _exportJsonFor(binding));
      return merge;
    } on MistakesShareException catch (e) {
      throw MistakesDriveException(
        'محتوى ملف درايف غير صالح ولم يُغيَّر شيء عندك: ${e.message}',
      );
    } finally {
      client.close();
    }
  }

  static Future<MistakesMergeResult> syncBinding(
    MistakesDriveBinding binding, {
    bool prompt = false,
  }) async {
    final merge = await _syncBinding(binding, prompt: prompt);
    await _upsertBinding(binding.copyWith(lastSyncAt: DateTime.now()));
    return merge;
  }

  /// مزامنة هادئة لكل الارتباطات (عند فتح المصحف الشخصي) — فشل ارتباط
  /// لا يمنع الباقي ولا يزعج المستخدم.
  static Future<void> syncAllQuiet() async {
    final all = bindings();
    var succeeded = 0;
    var failed = 0;
    for (final binding in all) {
      try {
        await syncBinding(binding);
        succeeded++;
      } catch (e, stack) {
        failed++;
        AppLogger.logFailure(
          'MistakesDrive',
          'quiet_sync_binding_failed',
          e,
          stack,
          {'scope': binding.scope},
        );
      }
    }
    AppLogger.logEvent('MistakesDrive', 'quiet_sync_finished', {
      'bindings': all.length,
      'succeeded': succeeded,
      'failed': failed,
    });
  }

  // ── الرفع التلقائي عند التعديل ──────────────────────────────────────

  static StreamSubscription<dynamic>? _watchSub;
  static Timer? _debounce;
  static bool _suppressAutoUpload = false;
  static bool _uploading = false;

  /// الاستماع لتغيّر الأخطاء ورفعها على الملفات المرتبطة بعد هدوء
  /// قصير. يُستدعى عند إقلاع التطبيق وبعد أي ربط جديد.
  static void startAutoUpload() {
    if (_watchSub != null) {
      AppLogger.logEvent('MistakesDrive', 'auto_upload_start_skipped', {
        'reason': 'already_watching',
      });
      return;
    }
    if (!MushafMistakeService.isInitialized) {
      AppLogger.logEvent('MistakesDrive', 'auto_upload_start_skipped', {
        'reason': 'mistake_service_not_initialized',
      });
      return;
    }
    _watchSub = MushafMistakeService.box.watch().listen((_) {
      if (_suppressAutoUpload || bindings().isEmpty) {
        AppLogger.logEvent('MistakesDrive', 'auto_upload_schedule_skipped', {
          'reason': _suppressAutoUpload
              ? 'suppressed_during_sync'
              : 'no_bindings',
        });
        return;
      }
      final replacedExisting = _debounce?.isActive ?? false;
      _debounce?.cancel();
      AppLogger.logEvent(
        'MistakesDrive',
        replacedExisting ? 'auto_upload_replaced' : 'auto_upload_scheduled',
        {'delayMs': 5000, 'bindingCount': bindings().length},
      );
      _debounce = Timer(const Duration(seconds: 5), () {
        unawaited(_uploadAll());
      });
    });
  }

  static Future<void> _uploadAll() async {
    if (_uploading) {
      AppLogger.logEvent('MistakesDrive', 'auto_upload_skipped', {
        'reason': 'already_uploading',
      });
      return;
    }
    _uploading = true;
    var succeeded = 0;
    var failed = 0;
    try {
      for (final binding in bindings()) {
        try {
          final client = await _client(prompt: false);
          try {
            await client.upload(binding.fileId, _exportJsonFor(binding));
            await _upsertBinding(binding.copyWith(lastSyncAt: DateTime.now()));
            succeeded++;
          } finally {
            client.close();
          }
        } catch (e, stack) {
          failed++;
          AppLogger.logFailure(
            'MistakesDrive',
            'auto_upload_binding_failed',
            e,
            stack,
            {'scope': binding.scope},
          );
        }
      }
      AppLogger.logEvent('MistakesDrive', 'auto_upload_finished', {
        'succeeded': succeeded,
        'failed': failed,
      });
    } finally {
      _uploading = false;
    }
  }

  // ── فك الربط ────────────────────────────────────────────────────────

  /// إيقاف المزامنة محليًا. لو المستخدم مالك الملف وطلب الإلغاء،
  /// تُسحب صلاحية اللينك فيصبح الملف خاصًا من جديد.
  static Future<void> unlink(
    MistakesDriveBinding binding, {
    bool revokeLink = false,
  }) async {
    if (revokeLink && binding.isOwner) {
      final client = await _client(prompt: true);
      try {
        await client.revokeAnyone(binding.fileId);
      } finally {
        client.close();
      }
    }
    final all = bindings()..removeWhere((b) => b.fileId == binding.fileId);
    await _saveBindings(all);
    AppLogger.logEvent('MistakesDrive', 'unlinked', {
      'scope': binding.scope,
      'revokeLink': revokeLink,
      'remainingBindings': all.length,
    });
  }
}

/// ارتباط واحد: ملف درايف ثابت ↔ وجهة أخطاء محلية.
class MistakesDriveBinding {
  final String fileId;
  final MistakeScope scope;
  final String? studentId;
  final String studentName;
  final bool isOwner;
  final DateTime? lastSyncAt;

  const MistakesDriveBinding({
    required this.fileId,
    required this.scope,
    required this.studentId,
    required this.studentName,
    required this.isOwner,
    this.lastSyncAt,
  });

  String get shareLink => MistakesDriveLinkService.shareLinkFor(fileId);

  MistakesDriveBinding copyWith({String? fileId, DateTime? lastSyncAt}) {
    return MistakesDriveBinding(
      fileId: fileId ?? this.fileId,
      scope: scope,
      studentId: studentId,
      studentName: studentName,
      isOwner: isOwner,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'fileId': fileId,
    'scope': scope.name,
    'studentId': studentId,
    'studentName': studentName,
    'isOwner': isOwner,
    'lastSyncAt': lastSyncAt?.toIso8601String(),
  };

  static MistakesDriveBinding? fromJson(Map<String, dynamic> json) {
    final fileId = json['fileId']?.toString() ?? '';
    final scope = MistakeScope.values
        .where((s) => s.name == json['scope'])
        .firstOrNull;
    if (fileId.isEmpty || scope == null) return null;
    return MistakesDriveBinding(
      fileId: fileId,
      scope: scope,
      studentId: json['studentId']?.toString(),
      studentName: json['studentName']?.toString() ?? '',
      isOwner: json['isOwner'] == true,
      lastSyncAt: DateTime.tryParse(json['lastSyncAt']?.toString() ?? ''),
    );
  }
}

/// خطأ ربط/مزامنة برسالة عربية جاهزة للعرض.
class MistakesDriveException implements Exception {
  final String message;
  const MistakesDriveException(this.message);
  @override
  String toString() => message;
}

/// واجهة درايف الدنيا التي يحتاجها الربط (قابلة للاستبدال في الاختبارات).
abstract class MistakesDriveClient {
  Future<String> createFile({required String name, required String content});
  Future<void> makeAnyoneEditor(String fileId);
  Future<String> download(String fileId);
  Future<void> upload(String fileId, String content);
  Future<void> revokeAnyone(String fileId);
  void close() {}
}

class _AuthHeadersClient extends http.BaseClient {
  final Map<String, String> _headers;
  final http.Client _inner = http.Client();
  _AuthHeadersClient(this._headers);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

class _GoogleDriveMistakesClient implements MistakesDriveClient {
  final _AuthHeadersClient _httpClient;
  late final drive.DriveApi _api;

  _GoogleDriveMistakesClient(Map<String, String> headers)
    : _httpClient = _AuthHeadersClient(headers) {
    _api = drive.DriveApi(_httpClient);
  }

  drive.Media _media(String content) {
    final bytes = utf8.encode(content);
    return drive.Media(Stream.value(bytes), bytes.length);
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on drive.DetailedApiRequestError catch (e, stack) {
      AppLogger.logFailure(
        'MistakesDrive',
        'drive_api_request_failed',
        e,
        stack,
        {'status': e.status},
      );
      throw MistakesDriveException(switch (e.status) {
        404 =>
          'ملف الأخطاء على درايف غير موجود — ربما حُذف أو أُلغي رابطه. '
              'أخطاؤك عندك لم تتغير.',
        403 =>
          'لا صلاحية للوصول إلى ملف الأخطاء — ربما ألغى المعلم الرابط. '
              'أخطاؤك عندك لم تتغير.',
        401 =>
          'انتهت جلسة درايف أو أُلغيت الصلاحية. سجّل الدخول وحاول مرة أخرى.',
        _ => 'تعذّرت مزامنة ملف الأخطاء مع درايف (${e.status}). حاول لاحقًا.',
      });
    } on MistakesDriveException {
      rethrow;
    } catch (e, stack) {
      AppLogger.logFailure('MistakesDrive', 'drive_sync_failed', e, stack);
      throw const MistakesDriveException(
        'تعذّرت مزامنة ملف الأخطاء مع درايف. تحقق من الإنترنت وحاول لاحقًا.',
      );
    }
  }

  @override
  Future<String> createFile({required String name, required String content}) {
    return _guard(() async {
      final created = await _api.files.create(
        drive.File(name: name, mimeType: 'application/json'),
        uploadMedia: _media(content),
      );
      final id = created.id;
      if (id == null || id.isEmpty) {
        throw const MistakesDriveException(
          'أُنشئ الملف على درايف بدون معرّف — حاول مرة أخرى.',
        );
      }
      return id;
    });
  }

  @override
  Future<void> makeAnyoneEditor(String fileId) {
    return _guard(
      () => _api.permissions.create(
        drive.Permission(type: 'anyone', role: 'writer'),
        fileId,
      ),
    );
  }

  @override
  Future<String> download(String fileId) {
    return _guard(() async {
      final media =
          await _api.files.get(
                fileId,
                downloadOptions: drive.DownloadOptions.fullMedia,
              )
              as drive.Media;
      final bytes = <int>[];
      await for (final chunk in media.stream) {
        bytes.addAll(chunk);
        if (bytes.length > MistakesShareService.maxFileBytes) {
          throw const MistakesDriveException(
            'ملف الأخطاء على درايف كبير جدًا ولا يمكن مزامنته.',
          );
        }
      }
      return utf8.decode(bytes);
    });
  }

  @override
  Future<void> upload(String fileId, String content) {
    return _guard(
      () =>
          _api.files.update(drive.File(), fileId, uploadMedia: _media(content)),
    );
  }

  @override
  Future<void> revokeAnyone(String fileId) {
    return _guard(() async {
      final permissions = await _api.permissions.list(fileId);
      for (final permission in permissions.permissions ?? const []) {
        if (permission.type == 'anyone' && permission.id != null) {
          await _api.permissions.delete(fileId, permission.id!);
        }
      }
    });
  }

  @override
  void close() => _httpClient.close();
}
