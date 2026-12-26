class BackupSyncSchedule {
  const BackupSyncSchedule._();

  static const Duration afterIsha = Duration(hours: 1);
  static const Duration retryInterval = Duration(hours: 1);
  static const Duration powerRecoveryRetryInterval = Duration(minutes: 30);
  static const int maxPowerRecoveryAttempts = 4;

  /// Silent retry ladder after a failed auto-sync: 5, then 15, then
  /// 60 minutes. No failure notification is shown while the ladder
  /// still has steps; only exhaustion (or interaction-required auth)
  /// notifies the user.
  static const List<Duration> silentRetryDelays = [
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(minutes: 60),
  ];

  /// Delay before silent retry number [attempt] (0-based), or null
  /// when the ladder is exhausted.
  static Duration? silentRetryDelay(int attempt) =>
      attempt >= 0 && attempt < silentRetryDelays.length
      ? silentRetryDelays[attempt]
      : null;

  static DateTime? nextSilentRetry({
    required DateTime now,
    required int attempt,
  }) {
    final delay = silentRetryDelay(attempt);
    return delay == null ? null : now.add(delay);
  }

  static DateTime nextDailyRun({
    required DateTime now,
    required DateTime todayIsha,
    required DateTime tomorrowIsha,
  }) {
    final todayTarget = todayIsha.add(afterIsha);
    return todayTarget.isAfter(now) ? todayTarget : tomorrowIsha.add(afterIsha);
  }

  static DateTime? nextHourlyRetry({
    required DateTime now,
    required DateTime fajr,
  }) {
    final retryAt = now.add(retryInterval);
    return retryAt.isBefore(fajr) ? retryAt : null;
  }

  static DateTime? nextPowerRecoveryRetry({
    required DateTime now,
    required int attemptsRemaining,
  }) {
    if (attemptsRemaining <= 0) return null;
    return now.add(powerRecoveryRetryInterval);
  }

  static int attemptsRemainingAfterPowerRecoveryAttempt(int attemptsRemaining) {
    return attemptsRemaining > 0 ? attemptsRemaining - 1 : 0;
  }

  static DateTime? retryDeadline({
    required DateTime now,
    required DateTime scheduledAt,
    required DateTime ishaOnScheduledDate,
    required DateTime fajrOnScheduledDate,
    required DateTime? fajrOnNextDate,
  }) {
    if (scheduledAt.isBefore(ishaOnScheduledDate) &&
        fajrOnScheduledDate.isAfter(now)) {
      return fajrOnScheduledDate;
    }
    if (fajrOnNextDate != null && fajrOnNextDate.isAfter(now)) {
      return fajrOnNextDate;
    }
    return null;
  }
}
