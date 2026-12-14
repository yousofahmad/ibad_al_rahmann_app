import 'dart:convert';

/// Read-only summary of one khatma (wird plan) inside a backup payload.
class BackupKhatmaSummary {
  final String name;

  /// Wirds already read (`currentWirdIndex` in the payload).
  final int completedWirds;
  final int totalWirds;

  const BackupKhatmaSummary({
    required this.name,
    required this.completedWirds,
    required this.totalWirds,
  });

  double get progress =>
      totalWirds <= 0 ? 0 : (completedWirds / totalWirds).clamp(0.0, 1.0);
}

/// Read-only summary of a downloaded backup, for «تحقق من النسخة».
///
/// Parsing is pure: it only reads the decoded payload map. It never
/// touches SharedPreferences, Hive, or any live data, so verifying a
/// backup cannot apply or mutate anything.
class BackupVerificationSummary {
  /// Payload `timestamp` (when the backup was generated), if parseable.
  final DateTime? backupDate;

  /// Drive file `modifiedTime`, when the summary came from Drive.
  final DateTime? remoteModifiedTime;

  final String? version;

  /// Days that have at least one recorded prayer in صلاتي
  /// (`prayer_focus_log_<date>` preference entries).
  final int salatiDayCount;

  /// Total individual recorded prayers across those days.
  final int salatiRecordCount;

  /// Stored unified صلاتي streak (`prayer_streak_unified`), if present.
  final int? streak;

  final List<BackupKhatmaSummary> khatmas;

  /// Archived + manually counted completed khatmas, if present.
  final int completedKhatmasCount;

  const BackupVerificationSummary({
    required this.backupDate,
    required this.remoteModifiedTime,
    required this.version,
    required this.salatiDayCount,
    required this.salatiRecordCount,
    required this.streak,
    required this.khatmas,
    required this.completedKhatmasCount,
  });

  static BackupVerificationSummary fromPayload(
    Map<String, dynamic> payload, {
    DateTime? remoteModifiedTime,
  }) {
    final prefs = payload['preferences'] is Map
        ? Map<String, dynamic>.from(payload['preferences'] as Map)
        : const <String, dynamic>{};

    var salatiDays = 0;
    var salatiRecords = 0;
    for (final entry in prefs.entries) {
      if (!entry.key.startsWith('prayer_focus_log_')) continue;
      final recorded = _recordedPrayersIn(entry.value);
      if (recorded > 0) {
        salatiDays++;
        salatiRecords += recorded;
      }
    }

    final streakValue = prefs['prayer_streak_unified'];

    return BackupVerificationSummary(
      backupDate: DateTime.tryParse(payload['timestamp']?.toString() ?? ''),
      remoteModifiedTime: remoteModifiedTime,
      version: payload['version']?.toString(),
      salatiDayCount: salatiDays,
      salatiRecordCount: salatiRecords,
      streak: streakValue is num ? streakValue.toInt() : null,
      khatmas: _khatmasFrom(payload, prefs),
      completedKhatmasCount: _completedKhatmasFrom(payload),
    );
  }

  /// Count recorded prayers in one day's log. The stored value is a JSON
  /// string mapping prayer name -> status (string / bool / map); a raw
  /// map is accepted too. Null/false/empty entries are not records.
  static int _recordedPrayersIn(Object? value) {
    Object? decoded = value;
    if (value is String) {
      if (value.isEmpty || value == '{}') return 0;
      try {
        decoded = jsonDecode(value);
      } catch (_) {
        return 0;
      }
    }
    if (decoded is! Map) return 0;
    return decoded.values.where(_isRecorded).length;
  }

  static bool _isRecorded(Object? value) {
    if (value == null || value == false) return false;
    if (value is String) return value.isNotEmpty;
    if (value is Map) {
      final status = value['status']?.toString() ?? '';
      return status.isNotEmpty;
    }
    return true;
  }

  static List<BackupKhatmaSummary> _khatmasFrom(
    Map<String, dynamic> payload,
    Map<String, dynamic> prefs,
  ) {
    // Primary source: the `khatmas` section (Hive appDataBox export),
    // whose values are khatma JSON strings. Fall back to the mirrored
    // `khatma_<id>` preferences only when that section has none, so a
    // khatma present in both places is never counted twice.
    final section = payload['khatmas'] is Map
        ? Map<String, dynamic>.from(payload['khatmas'] as Map)
        : const <String, dynamic>{};
    var entries = section.entries
        .where((e) => e.key.startsWith('khatma_'))
        .toList();
    if (entries.isEmpty) {
      entries = prefs.entries
          .where(
            (e) =>
                e.key.startsWith('khatma_') &&
                !e.key.startsWith('khatma_alarm_slot'),
          )
          .toList();
    }

    final summaries = <BackupKhatmaSummary>[];
    final seenIds = <String>{};
    for (final entry in entries) {
      final khatma = _decodeMap(entry.value);
      if (khatma == null) continue;
      final id = khatma['id']?.toString() ?? entry.key;
      if (!seenIds.add(id)) continue;
      final wirds = khatma['wirds'];
      final total = wirds is List ? wirds.length : 0;
      final current = khatma['currentWirdIndex'];
      summaries.add(
        BackupKhatmaSummary(
          name: khatma['name']?.toString() ?? 'ختمة',
          completedWirds: current is num ? current.toInt().clamp(0, total) : 0,
          totalWirds: total,
        ),
      );
    }
    return summaries;
  }

  static int _completedKhatmasFrom(Map<String, dynamic> payload) {
    final section = payload['khatmas'] is Map
        ? Map<String, dynamic>.from(payload['khatmas'] as Map)
        : const <String, dynamic>{};
    var count = 0;
    final archived = section['completed_khatmas_list'];
    Object? decoded = archived;
    if (archived is String && archived.isNotEmpty) {
      try {
        decoded = jsonDecode(archived);
      } catch (_) {
        decoded = null;
      }
    }
    if (decoded is List) count += decoded.length;
    final manual = section['manual_completed_khatmas_count'];
    if (manual is num) count += manual.toInt();
    if (manual is String) count += int.tryParse(manual) ?? 0;
    return count < 0 ? 0 : count;
  }

  static Map<String, dynamic>? _decodeMap(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}

/// Outcome of a read-only Drive backup verification: either a [summary]
/// or a user-facing [errorMessage], never both.
class BackupVerificationResult {
  final BackupVerificationSummary? summary;
  final String? errorMessage;

  const BackupVerificationResult.success(this.summary) : errorMessage = null;
  const BackupVerificationResult.failure(this.errorMessage) : summary = null;

  bool get isSuccess => summary != null;
}
