import 'dart:math';

typedef StudyDay = ({DateTime date, int questions});

/// Distributes the unused question pool over the selected calendar days.
/// Constructing each local date keeps the schedule stable across DST changes.
List<StudyDay> studySchedule({
  required DateTime today,
  required DateTime deadline,
  required Set<int> weekdays,
  required int remaining,
}) {
  final first = DateTime(today.year, today.month, today.day);
  final last = DateTime(deadline.year, deadline.month, deadline.day);
  final dates = <DateTime>[];
  for (var day = first; !day.isAfter(last);
      day = DateTime(day.year, day.month, day.day + 1)) {
    if (weekdays.contains(day.weekday)) dates.add(day);
  }
  if (dates.isEmpty) return const [];
  final count = max(0, remaining);
  // Keep daily targets at most one question apart, rounding earlier days up.
  final base = count ~/ dates.length;
  final extra = count % dates.length;
  return [
    for (var i = 0; i < dates.length; i++)
      (date: dates[i], questions: base + (i < extra ? 1 : 0)),
  ];
}

/// Gives the first finish date possible at the chosen daily capacity.
DateTime? earliestStudyFinish({
  required DateTime today,
  required Set<int> weekdays,
  required int remaining,
  required int dailyLimit,
}) {
  if (remaining < 1 || dailyLimit < 1) return null;
  final days = [
    for (var offset = 0; offset < 7; offset++)
      if (weekdays.contains((today.weekday - 1 + offset) % 7 + 1)) offset,
  ];
  if (days.isEmpty) return null;
  final finalDayIndex = (remaining - 1) ~/ dailyLimit;
  final weeks = finalDayIndex ~/ days.length;
  final offset = weeks * 7 + days[finalDayIndex % days.length];
  return DateTime(today.year, today.month, today.day + offset);
}
