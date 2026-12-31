import 'dart:math' as math;

import 'package:shamsi_date/shamsi_date.dart';

import '../../../../core/utils/persian_text.dart';

enum StudyMode { regular, focus }

enum StudySessionState { active, paused, finished, recovered }

/// Formats a local [DateTime] into `YYYY-MM-DD` (Gregorian attribution key).
String toLocalDateKey(DateTime dt) {
  final l = dt.isUtc ? dt.toLocal() : dt;
  return '${l.year.toString().padLeft(4, '0')}-'
      '${l.month.toString().padLeft(2, '0')}-'
      '${l.day.toString().padLeft(2, '0')}';
}

DateTime? parseLocalDateKey(String key) {
  final parts = key.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null ||
      m == null ||
      d == null ||
      m < 1 ||
      m > 12 ||
      d < 1 ||
      d > 31) {
    return null;
  }
  return DateTime(y, m, d);
}

/// Splits an elapsed duration across local calendar midnights.
///
/// The sum of returned segment durations always equals `durationMs` (when
/// `durationMs > 0`). Handles leap days, DST shifts, and multi-day spans
/// without double counting.
List<({String localDate, int durationMs, int utcOffsetMinutes})>
splitDurationByLocalMidnight({
  required DateTime endLocal,
  required int durationMs,
}) {
  if (durationMs <= 0) return const [];
  final end = endLocal.isUtc ? endLocal.toLocal() : endLocal;
  final start = end.subtract(Duration(milliseconds: durationMs));

  if (toLocalDateKey(start) == toLocalDateKey(end)) {
    return [
      (
        localDate: toLocalDateKey(end),
        durationMs: durationMs,
        utcOffsetMinutes: end.timeZoneOffset.inMinutes,
      ),
    ];
  }

  final slices = <({String localDate, int durationMs, int utcOffsetMinutes})>[];
  var cursor = start;
  var remaining = durationMs;

  while (remaining > 0) {
    final nextMidnight = DateTime(cursor.year, cursor.month, cursor.day + 1);
    final availableMs = nextMidnight.difference(cursor).inMilliseconds;
    final take = availableMs <= 0
        ? remaining
        : math.min(remaining, availableMs);
    slices.add((
      localDate: toLocalDateKey(cursor),
      durationMs: take,
      utcOffsetMinutes: cursor.timeZoneOffset.inMinutes,
    ));
    remaining -= take;
    cursor = nextMidnight;
  }
  return slices;
}

class StudySession {
  const StudySession({
    required this.id,
    required this.documentId,
    required this.mode,
    required this.startedAtUtc,
    this.endedAtUtc,
    this.activeDurationMs = 0,
    this.state = StudySessionState.active,
  });

  final String id;
  final String documentId;
  final StudyMode mode;
  final DateTime startedAtUtc;
  final DateTime? endedAtUtc;
  final int activeDurationMs;
  final StudySessionState state;

  StudySession copyWith({
    DateTime? endedAtUtc,
    int? activeDurationMs,
    StudySessionState? state,
    StudyMode? mode,
  }) => StudySession(
    id: id,
    documentId: documentId,
    mode: mode ?? this.mode,
    startedAtUtc: startedAtUtc,
    endedAtUtc: endedAtUtc ?? this.endedAtUtc,
    activeDurationMs: activeDurationMs ?? this.activeDurationMs,
    state: state ?? this.state,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'documentId': documentId,
    'mode': mode.name,
    'startedAtUtc': startedAtUtc.toUtc().toIso8601String(),
    if (endedAtUtc != null) 'endedAtUtc': endedAtUtc!.toUtc().toIso8601String(),
    'activeDurationMs': activeDurationMs,
    'state': state.name,
  };

  static StudySession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final docId = raw['documentId'];
    final startRaw = raw['startedAtUtc'];
    final start = startRaw is String
        ? DateTime.tryParse(startRaw)?.toUtc()
        : null;
    if (id is! String || id.isEmpty || docId is! String || start == null) {
      return null;
    }
    final endedRaw = raw['endedAtUtc'];
    final ended = endedRaw is String
        ? DateTime.tryParse(endedRaw)?.toUtc()
        : null;
    final mode = raw['mode'] == 'focus' ? StudyMode.focus : StudyMode.regular;
    final state = switch (raw['state']) {
      'active' => StudySessionState.active,
      'paused' => StudySessionState.paused,
      'recovered' => StudySessionState.recovered,
      _ => StudySessionState.finished,
    };
    final msRaw = raw['activeDurationMs'];
    final ms = msRaw is int && msRaw >= 0 ? msRaw : 0;
    return StudySession(
      id: id,
      documentId: docId,
      mode: mode,
      startedAtUtc: start,
      endedAtUtc: ended,
      activeDurationMs: ms,
      state: state,
    );
  }
}

/// Disjoint, non-overlapping segment attributed to a single local day.
///
/// Focus minutes ([isFocus] == true) are a subset of total study time and must
/// NEVER be added on top of `totalMs`.
class StudySegment {
  const StudySegment({
    required this.id,
    required this.sessionId,
    required this.documentId,
    required this.checkpointSequence,
    required this.localDate,
    required this.utcOffsetMinutes,
    required this.activeDurationMs,
    required this.isFocus,
  });

  final String id;
  final String sessionId;
  final String documentId;
  final int checkpointSequence;
  final String localDate;
  final int utcOffsetMinutes;
  final int activeDurationMs;
  final bool isFocus;

  Map<String, dynamic> toJson() => {
    'id': id,
    'sessionId': sessionId,
    'documentId': documentId,
    'checkpointSequence': checkpointSequence,
    'localDate': localDate,
    'utcOffsetMinutes': utcOffsetMinutes,
    'activeDurationMs': activeDurationMs,
    'isFocus': isFocus,
  };

  static StudySegment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final sessionId = raw['sessionId'];
    final docId = raw['documentId'];
    final seq = raw['checkpointSequence'];
    final date = raw['localDate'];
    final ms = raw['activeDurationMs'];
    if (id is! String ||
        sessionId is! String ||
        seq is! int ||
        seq < 1 ||
        date is! String ||
        parseLocalDateKey(date) == null ||
        ms is! int ||
        ms < 0) {
      return null;
    }
    final offsetRaw = raw['utcOffsetMinutes'];
    return StudySegment(
      id: id,
      sessionId: sessionId,
      documentId: docId is String ? docId : 'anonymous',
      checkpointSequence: seq,
      localDate: date,
      utcOffsetMinutes: offsetRaw is int ? offsetRaw : 0,
      activeDurationMs: ms,
      isFocus: raw['isFocus'] == true,
    );
  }
}

class StudyGoal {
  const StudyGoal({
    this.dailyTargetMinutes = 30,
    this.enabled = false,
    this.updatedAtUtc,
  });

  final int dailyTargetMinutes;
  final bool enabled;
  final DateTime? updatedAtUtc;

  StudyGoal copyWith({
    int? dailyTargetMinutes,
    bool? enabled,
    DateTime? updatedAtUtc,
  }) => StudyGoal(
    dailyTargetMinutes: (dailyTargetMinutes ?? this.dailyTargetMinutes).clamp(
      0,
      720,
    ),
    enabled: enabled ?? this.enabled,
    updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
  );

  Map<String, dynamic> toJson() => {
    'dailyTargetMinutes': dailyTargetMinutes,
    'enabled': enabled,
    if (updatedAtUtc != null)
      'updatedAtUtc': updatedAtUtc!.toUtc().toIso8601String(),
  };

  factory StudyGoal.fromJson(Object? raw) {
    if (raw is! Map) return const StudyGoal();
    final mins = raw['dailyTargetMinutes'];
    final enabled = raw['enabled'];
    final updatedRaw = raw['updatedAtUtc'];
    return StudyGoal(
      dailyTargetMinutes: mins is int ? mins.clamp(0, 720) : 30,
      enabled: enabled == true,
      updatedAtUtc: updatedRaw is String
          ? DateTime.tryParse(updatedRaw)?.toUtc()
          : null,
    );
  }
}

class StudySettings {
  const StudySettings({
    this.trackingEnabled = true,
    this.inactivityCheckEnabled = true,
    this.inactivityMinutes = 10,
    this.countBackgroundTts = false,
    this.goal = const StudyGoal(),
  });

  final bool trackingEnabled;
  final bool inactivityCheckEnabled;
  final int inactivityMinutes;
  final bool countBackgroundTts;
  final StudyGoal goal;

  StudySettings copyWith({
    bool? trackingEnabled,
    bool? inactivityCheckEnabled,
    int? inactivityMinutes,
    bool? countBackgroundTts,
    StudyGoal? goal,
  }) => StudySettings(
    trackingEnabled: trackingEnabled ?? this.trackingEnabled,
    inactivityCheckEnabled:
        inactivityCheckEnabled ?? this.inactivityCheckEnabled,
    inactivityMinutes: (inactivityMinutes ?? this.inactivityMinutes).clamp(
      5,
      30,
    ),
    countBackgroundTts: countBackgroundTts ?? this.countBackgroundTts,
    goal: goal ?? this.goal,
  );

  Map<String, dynamic> toJson() => {
    'trackingEnabled': trackingEnabled,
    'inactivityCheckEnabled': inactivityCheckEnabled,
    'inactivityMinutes': inactivityMinutes,
    'countBackgroundTts': countBackgroundTts,
    'goal': goal.toJson(),
  };

  factory StudySettings.fromJson(Object? raw) {
    if (raw is! Map) return const StudySettings();
    final mins = raw['inactivityMinutes'];
    return StudySettings(
      trackingEnabled: raw['trackingEnabled'] != false,
      inactivityCheckEnabled: raw['inactivityCheckEnabled'] != false,
      inactivityMinutes: mins is int ? mins.clamp(5, 30) : 10,
      countBackgroundTts: raw['countBackgroundTts'] == true,
      goal: StudyGoal.fromJson(raw['goal']),
    );
  }
}

class DailyStudySummary {
  const DailyStudySummary({
    required this.localDate,
    required this.label,
    required this.totalMs,
    required this.focusMs,
    required this.sessionCount,
    this.hasRecordedData = false,
  });

  final String localDate;
  final String label;
  final int totalMs;
  final int focusMs;
  final int sessionCount;
  final bool hasRecordedData;

  int get totalMinutes => totalMs ~/ 60000;
  int get focusMinutes => focusMs ~/ 60000;
}

class MonthStudySummary {
  const MonthStudySummary({
    required this.year,
    required this.month,
    required this.isSolar,
    required this.monthLabel,
    required this.dateRangeLabel,
    required this.daysInMonth,
    required this.elapsedDays,
    required this.isPartialMonth,
    required this.totalMs,
    required this.focusMs,
    required this.activeDays,
    required this.averagePerDayMs,
    required this.completedDocsCount,
    required this.dailyBars,
  });

  final int year;
  final int month;
  final bool isSolar;
  final String monthLabel;
  final String dateRangeLabel;
  final int daysInMonth;
  final int elapsedDays;
  final bool isPartialMonth;
  final int totalMs;
  final int focusMs;
  final int activeDays;
  final int averagePerDayMs;
  final int completedDocsCount;
  final List<DailyStudySummary> dailyBars;

  bool get isEmpty => totalMs <= 0;
}

const List<String> _faMonths = [
  'فروردین',
  'اردیبهشت',
  'خرداد',
  'تیر',
  'مرداد',
  'شهریور',
  'مهر',
  'آبان',
  'آذر',
  'دی',
  'بهمن',
  'اسفند',
];

const List<String> _enMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _faWeekShort = ['د', 'س', 'چ', 'پ', 'ج', 'ش', 'ی'];
const List<String> _enWeekShort = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

String formatStudyDuration(int ms, {required bool fa}) {
  if (ms <= 0) return fa ? '۰ دقیقه' : '0 min';
  final totalMinutes = ms ~/ 60000;
  if (totalMinutes == 0) {
    return fa ? 'کمتر از ۱ دقیقه' : '< 1 min';
  }
  final hours = totalMinutes ~/ 60;
  final mins = totalMinutes % 60;
  if (hours == 0) {
    return fa ? '${toPersianDigits('$mins')} دقیقه' : '$mins min';
  }
  if (mins == 0) {
    return fa ? '${toPersianDigits('$hours')} ساعت' : '$hours h';
  }
  return fa
      ? '${toPersianDigits('$hours')} ساعت و ${toPersianDigits('$mins')} دقیقه'
      : '$hours h $mins min';
}

/// Goal progress percentage allowing >100% in text; cap separately for bars.
int? computeGoalPercent(int totalMs, StudyGoal goal) {
  if (!goal.enabled || goal.dailyTargetMinutes <= 0) return null;
  final targetMs = goal.dailyTargetMinutes * 60000;
  return ((totalMs * 100) / targetMs).round();
}

DailyStudySummary aggregateDay({
  required DateTime localDay,
  required List<StudySegment> segments,
  required List<StudySession> sessions,
  required bool fa,
}) {
  final key = toLocalDateKey(localDay);
  var totalMs = 0;
  var focusMs = 0;
  var hasData = false;
  final daySessionIds = <String>{};
  for (final seg in segments) {
    if (seg.localDate != key) continue;
    hasData = true;
    totalMs += seg.activeDurationMs;
    if (seg.isFocus) focusMs += seg.activeDurationMs;
    daySessionIds.add(seg.sessionId);
  }
  for (final s in sessions) {
    if (toLocalDateKey(s.startedAtUtc.toLocal()) == key &&
        s.activeDurationMs > 0) {
      daySessionIds.add(s.id);
    }
  }
  final label = fa
      ? _faWeekShort[localDay.weekday - 1]
      : _enWeekShort[localDay.weekday - 1];
  return DailyStudySummary(
    localDate: key,
    label: label,
    totalMs: totalMs,
    focusMs: focusMs,
    sessionCount: daySessionIds.length,
    hasRecordedData: hasData,
  );
}

List<DailyStudySummary> aggregateWeek({
  required DateTime todayLocal,
  required List<StudySegment> segments,
  required List<StudySession> sessions,
  required bool fa,
}) {
  final anchor = DateTime(todayLocal.year, todayLocal.month, todayLocal.day);
  return [
    for (var offset = 6; offset >= 0; offset--)
      aggregateDay(
        localDay: anchor.subtract(Duration(days: offset)),
        segments: segments,
        sessions: sessions,
        fa: fa,
      ),
  ];
}

int _gregorianDaysInMonth(int year, int month) =>
    DateTime(year, month + 1, 0).day;

/// Aggregates non-overlapping segments for a Solar (Jalali) or Gregorian month.
MonthStudySummary aggregateMonth({
  required int year,
  required int month,
  required bool isSolar,
  required DateTime todayLocal,
  required List<StudySegment> segments,
  required List<DateTime> completedDatesUtc,
}) {
  final todayDate = DateTime(todayLocal.year, todayLocal.month, todayLocal.day);
  final daysInMonth = isSolar
      ? Jalali(year, month, 1).monthLength
      : _gregorianDaysInMonth(year, month);

  final startLocal = isSolar
      ? Jalali(year, month, 1).toDateTime()
      : DateTime(year, month, 1);
  final endLocal = isSolar
      ? Jalali(year, month, daysInMonth).toDateTime()
      : DateTime(year, month, daysInMonth);

  final isCurrentMonth =
      !todayDate.isBefore(startLocal) && !todayDate.isAfter(endLocal);
  final isFutureMonth = todayDate.isBefore(startLocal);
  final elapsedDays = isFutureMonth
      ? 0
      : isCurrentMonth
      ? (todayDate.difference(startLocal).inDays + 1).clamp(1, daysInMonth)
      : daysInMonth;

  final byDay = <String, ({int total, int focus})>{};
  for (final seg in segments) {
    final prev = byDay[seg.localDate];
    byDay[seg.localDate] = (
      total: (prev?.total ?? 0) + seg.activeDurationMs,
      focus: (prev?.focus ?? 0) + (seg.isFocus ? seg.activeDurationMs : 0),
    );
  }

  final bars = <DailyStudySummary>[];
  var totalMs = 0;
  var focusMs = 0;
  var activeDays = 0;

  for (var d = 1; d <= daysInMonth; d++) {
    final dayLocal = DateTime(
      startLocal.year,
      startLocal.month,
      startLocal.day + (d - 1),
    );
    final key = toLocalDateKey(dayLocal);
    final entry = byDay[key];
    final dayTotal = entry?.total ?? 0;
    final dayFocus = entry?.focus ?? 0;
    totalMs += dayTotal;
    focusMs += dayFocus;
    if (dayTotal > 0) activeDays++;
    bars.add(
      DailyStudySummary(
        localDate: key,
        label: isSolar ? toPersianDigits('$d') : '$d',
        totalMs: dayTotal,
        focusMs: dayFocus,
        sessionCount: 0,
        hasRecordedData: entry != null,
      ),
    );
  }

  var completedCount = 0;
  for (final utc in completedDatesUtc) {
    final l = utc.toLocal();
    final localDay = DateTime(l.year, l.month, l.day);
    if (!localDay.isBefore(startLocal) && !localDay.isAfter(endLocal)) {
      completedCount++;
    }
  }

  final avgDenom = elapsedDays > 0 ? elapsedDays : daysInMonth;
  final avgMs = avgDenom > 0 ? totalMs ~/ avgDenom : 0;

  final monthLabel = isSolar
      ? '${_faMonths[month - 1]} ${toPersianDigits('$year')}'
      : '${_enMonths[month - 1]} $year';
  final rangeLabel = isSolar
      ? '${toPersianDigits('1')} تا ${toPersianDigits('$elapsedDays')} ${_faMonths[month - 1]}${isCurrentMonth && elapsedDays < daysInMonth ? ' (تا امروز)' : ''}'
      : '${_enMonths[month - 1]} 1–$elapsedDays${isCurrentMonth && elapsedDays < daysInMonth ? ' (so far)' : ''}';

  return MonthStudySummary(
    year: year,
    month: month,
    isSolar: isSolar,
    monthLabel: monthLabel,
    dateRangeLabel: rangeLabel,
    daysInMonth: daysInMonth,
    elapsedDays: elapsedDays,
    isPartialMonth: isCurrentMonth && elapsedDays < daysInMonth,
    totalMs: totalMs,
    focusMs: focusMs,
    activeDays: activeDays,
    averagePerDayMs: avgMs,
    completedDocsCount: completedCount,
    dailyBars: bars,
  );
}
