import 'dart:async';

enum PrayerLocationFixSource { currentPosition, lastKnownPosition }

class PrayerLocationFix {
  const PrayerLocationFix({
    required this.latitude,
    required this.longitude,
    this.timestamp,
    this.accuracy,
  });

  final double latitude;
  final double longitude;
  final DateTime? timestamp;
  final double? accuracy;
}

class PrayerLocationResolution {
  const PrayerLocationResolution({
    required this.fix,
    required this.source,
    this.currentFailure,
    this.lastKnownFailure,
  });

  final PrayerLocationFix? fix;
  final PrayerLocationFixSource? source;
  final String? currentFailure;
  final String? lastKnownFailure;
}

class PrayerLocationAcquisitionException implements Exception {
  const PrayerLocationAcquisitionException(this.reason);

  final String reason;
}

class PrayerLocationResolver {
  const PrayerLocationResolver._();

  /// A last-known fix this fresh is used BEFORE waiting on GPS: the
  /// 6s current-fix timeout fired repeatedly on 2026-12-23 (before
  /// Asr/Maghrib/Isha) even though a usable cached fix existed, and
  /// every timeout rebuilt notifications from stale coordinates.
  static const freshLastKnownMaxAge = Duration(minutes: 10);

  static Future<PrayerLocationResolution> resolve({
    required Future<PrayerLocationFix> Function() getCurrentFix,
    required Future<PrayerLocationFix?> Function() getLastKnownFix,
    DateTime? newerThan,
    bool preferFreshLastKnown = true,
    DateTime Function()? clock,
  }) async {
    final now = (clock ?? DateTime.now)();
    PrayerLocationFix? lastKnownFix;
    String? lastKnownFailure;
    var lastKnownChecked = false;
    Future<PrayerLocationFix?> checkLastKnown() async {
      if (lastKnownChecked) return lastKnownFix;
      lastKnownChecked = true;
      try {
        lastKnownFix = await getLastKnownFix();
      } catch (error) {
        lastKnownFailure = _safeFailureReason(error);
      }
      return lastKnownFix;
    }

    if (preferFreshLastKnown) {
      final cached = await checkLastKnown();
      final ts = cached?.timestamp;
      if (cached != null &&
          ts != null &&
          !ts.isAfter(now.add(const Duration(minutes: 1))) &&
          now.difference(ts) <= freshLastKnownMaxAge) {
        return PrayerLocationResolution(
          fix: cached,
          source: PrayerLocationFixSource.lastKnownPosition,
        );
      }
    }

    String? currentFailure;
    try {
      final currentFix = await getCurrentFix();
      if (newerThan != null) {
        final timestamp = currentFix.timestamp;
        if (timestamp == null) {
          throw const PrayerLocationAcquisitionException(
            'current_fix_timestamp_unavailable',
          );
        }
        if (!timestamp.isAfter(newerThan)) {
          throw const PrayerLocationAcquisitionException(
            'current_fix_not_newer_than_saved',
          );
        }
      }
      return PrayerLocationResolution(
        fix: currentFix,
        source: PrayerLocationFixSource.currentPosition,
        lastKnownFailure: lastKnownFailure,
      );
    } catch (error) {
      currentFailure = _safeFailureReason(error);
    }

    final fallback = await checkLastKnown();
    if (fallback != null) {
      return PrayerLocationResolution(
        fix: fallback,
        source: PrayerLocationFixSource.lastKnownPosition,
        currentFailure: currentFailure,
      );
    }
    return PrayerLocationResolution(
      fix: null,
      source: null,
      currentFailure: currentFailure,
      lastKnownFailure: lastKnownFailure,
    );
  }

  static String _safeFailureReason(Object error) {
    if (error is TimeoutException) return 'timeout';
    if (error is PrayerLocationAcquisitionException) return error.reason;
    return error.runtimeType.toString();
  }
}
