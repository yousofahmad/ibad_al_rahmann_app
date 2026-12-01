/// Pure-Dart Hijri resolution policy.
///
/// No Flutter imports on purpose: this file must stay runnable with a
/// standalone Dart SDK (`dart analyze`, `dart run`) so the policy can be
/// verified without a Flutter toolchain.
///
/// Policy (decided by Yousef, 2026-11-29):
///
/// * Egypt: Dar Al-Ifta is PRIMARY, refreshed daily. The Egyptian Survey
///   Authority table is the BACKUP, used when the API is unreachable.
///   A non-Egypt country uses the ready-made `hijri` library conversion
///   (that path lives in [PrayerService], not here).
/// * When Dar Al-Ifta disagrees with the Survey table, Dar wins. The
///   disagreement is recorded as a [DarCorrection] anchored on the civil
///   date it was observed, and it lapses on the next successful Survey
///   re-sync that agrees with it. The app never silently shows a Survey
///   date the API has contradicted.
/// * A correction advances by civil days from its anchor and NEVER guesses
///   whether a month ends on 29 or 30: the advance caps at day 29. Past
///   that, the Survey row (or nothing) is shown until the API answers.
/// * The day-29 night check (see [Day29Check]) decides 30 vs 1st of the
///   next month from the API after midnight.
///
/// A bare Hijri day/month/year value. The calendar layer converts to and
/// from [EgyptianHijriDate]; this type keeps the policy free of Flutter.
class HijriDay {
  final int day, month, year;
  const HijriDay(this.day, this.month, this.year);

  bool get isValid =>
      day >= 1 && day <= 30 && month >= 1 && month <= 12 && year >= 1;

  Map<String, int> toJson() => {'day': day, 'month': month, 'year': year};

  static HijriDay? parse(dynamic raw) {
    if (raw is! Map) return null;
    final d = raw['day'], m = raw['month'], y = raw['year'];
    if (d is! int || m is! int || y is! int) return null;
    final value = HijriDay(d, m, y);
    return value.isValid ? value : null;
  }

  @override
  bool operator ==(Object other) =>
      other is HijriDay &&
      other.day == day &&
      other.month == month &&
      other.year == year;

  @override
  int get hashCode => Object.hash(day, month, year);

  @override
  String toString() => '$day/$month/$year';
}

/// A Dar Al-Ifta correction: on [anchorCivil] (yyyy-MM-dd) the API said
/// [dar] while the Survey table said something else (by [delta] days).
/// The correction stays active until the next successful Survey re-sync
/// agrees with the API value, then it lapses.
class DarCorrection {
  final String anchorCivil;
  final HijriDay dar;
  final String appliedAt;
  final int delta;

  const DarCorrection({
    required this.anchorCivil,
    required this.dar,
    required this.appliedAt,
    required this.delta,
  });

  /// Advance the anchored Dar value to [civilDate] by civil days.
  ///
  /// Returns null when [civilDate] is before the anchor, or when the
  /// advance would pass day 29: without the API we cannot know whether
  /// the month has 30 days or the next month already started.
  HijriDay? advanceTo(DateTime civilDate) {
    final anchor = _parseCivilKey(anchorCivil);
    if (anchor == null) return null;
    final target = DateTime.utc(civilDate.year, civilDate.month, civilDate.day);
    final offset = target.difference(anchor).inDays;
    if (offset < 0) return null;
    final day = dar.day + offset;
    if (day > 29) return null;
    return HijriDay(day, dar.month, dar.year);
  }

  /// "1448-6" style key of the Hijri month this correction belongs to.
  String get hijriMonthKey => '${dar.year}-${dar.month}';

  Map<String, dynamic> toJson() => {
    'anchorCivil': anchorCivil,
    'day': dar.day,
    'month': dar.month,
    'year': dar.year,
    'appliedAt': appliedAt,
    'delta': delta,
    'source': 'dar_alifta',
  };

  static DarCorrection? parse(dynamic raw) {
    if (raw is! Map) return null;
    final anchor = raw['anchorCivil'];
    final appliedAt = raw['appliedAt'];
    final delta = raw['delta'];
    if (anchor is! String || appliedAt is! String || delta is! int) {
      return null;
    }
    if (_parseCivilKey(anchor) == null ||
        DateTime.tryParse(appliedAt) == null) {
      return null;
    }
    final dar = HijriDay.parse(raw);
    if (dar == null) return null;
    return DarCorrection(
      anchorCivil: anchor,
      dar: dar,
      appliedAt: appliedAt,
      delta: delta,
    );
  }

  static DateTime? _parseCivilKey(String key) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) return null;
    final date = DateTime.tryParse('${key}T00:00:00Z');
    if (date == null) return null;
    final rebuilt =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    return rebuilt == key ? date : null;
  }
}

/// The single resolved Hijri date for one civil date, with its provenance.
class ResolvedHijri {
  final HijriDay date;

  /// 'user_confirmation' | 'dar_alifta' | 'dar_alifta_correction' |
  /// 'survey_authority'
  final String source;

  /// True only when the value is a fresh Dar Al-Ifta reading for today.
  final bool verified;

  const ResolvedHijri({
    required this.date,
    required this.source,
    required this.verified,
  });
}

/// The one decision function for Egyptian dates.
///
/// Priority: explicit user confirmation > fresh Dar Al-Ifta value for today
/// > active Dar correction (advanced by civil days, capped at 29) >
/// Survey Authority row. Returns null when no source has a date — the
/// caller must then show an "unverified" state, never a fabricated date.
class HijriDateResolver {
  static ResolvedHijri? resolveEgyptian({
    required DateTime civilDate,
    HijriDay? userConfirmed,
    HijriDay? darToday,
    HijriDay? surveyToday,
    DarCorrection? correction,
  }) {
    if (userConfirmed != null) {
      return ResolvedHijri(
        date: userConfirmed,
        source: 'user_confirmation',
        verified: true,
      );
    }
    if (darToday != null) {
      return ResolvedHijri(
        date: darToday,
        source: 'dar_alifta',
        verified: true,
      );
    }
    final advanced = correction?.advanceTo(civilDate);
    if (advanced != null) {
      return ResolvedHijri(
        date: advanced,
        source: 'dar_alifta_correction',
        verified: false,
      );
    }
    if (surveyToday != null) {
      return ResolvedHijri(
        date: surveyToday,
        source: 'survey_authority',
        verified: false,
      );
    }
    return null;
  }

  static String civilKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

/// The end-of-month check (Yousef's rule).
///
/// On the civil morning after a Hijri day 29, the Dar Al-Ifta API serves
/// the new day: either day 30 of the same month or day 1 of the next
/// month (the sighting is decided after Maghrib, the API updates with the
/// natural day, sometimes around 01:00). The check runs once per Hijri
/// month, at/after 00:30 Cairo time, with a retry at/after 01:30 when the
/// first attempt is inconclusive.
class Day29Check {
  /// [cairoNow] is the current time in Africa/Cairo.
  /// [yesterdayEffective] is the resolved Hijri date for yesterday.
  /// [alreadyCheckedMonthKey] is the "year-month" key of the Hijri month
  /// already checked this cycle (e.g. "1448-6"), or null.
  static bool isDue({
    required DateTime cairoNow,
    required HijriDay? yesterdayEffective,
    required String? alreadyCheckedMonthKey,
  }) {
    if (yesterdayEffective == null || yesterdayEffective.day != 29) {
      return false;
    }
    final key =
        '${yesterdayEffective.year}-${yesterdayEffective.month}';
    if (alreadyCheckedMonthKey == key) return false;
    // The API updates with the natural day; before 00:30 the new day's
    // value may not be published yet, so wait for the scheduled run.
    return cairoNow.hour * 60 + cairoNow.minute >= 30;
  }

  /// Key identifying the Hijri month that just ended on a 29th.
  static String monthKey(HijriDay day29) => '${day29.year}-${day29.month}';
}
