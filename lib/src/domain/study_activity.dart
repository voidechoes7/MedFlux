/// Activity uses the device's local calendar. Repeated scored attempts count;
/// omitted answers do not advance a daily goal or a study streak.
class StudyActivityDay {
  const StudyActivityDay({required this.date, this.answered = 0,
    this.correct = 0, this.seconds = 0});
  final DateTime date;
  final int answered;
  final int correct;
  final int seconds;
  double get accuracy => answered == 0 ? 0 : correct / answered;
}

class StudyActivity {
  const StudyActivity({required this.days, required this.streak});
  final List<StudyActivityDay> days;
  final int streak;
  StudyActivityDay get today => days.last;
  int get weekAnswered => days.fold(0, (sum, day) => sum + day.answered);

  factory StudyActivity.fromAttempts(Iterable<Map<String, Object?>> attempts,
      {required DateTime now}) {
    final today = DateTime(now.year, now.month, now.day);
    final totals = <DateTime, List<int>>{};
    for (final row in attempts) {
      if (row['result'] != 'correct' && row['result'] != 'incorrect') continue;
      final timestamp = row['answered_at_ms'];
      if (timestamp is! num) continue;
      final instant = DateTime.fromMillisecondsSinceEpoch(timestamp.toInt());
      if (instant.isAfter(now)) continue;
      final date = DateTime(instant.year, instant.month, instant.day);
      final total = totals.putIfAbsent(date, () => [0, 0, 0]);
      total[0]++;
      if (row['result'] == 'correct') total[1]++;
      total[2] += ((row['time_spent_seconds'] as num?)?.toInt() ?? 0)
          .clamp(0, 86400).toInt();
    }
    DateTime previous(DateTime day) => DateTime(day.year, day.month, day.day - 1);
    var cursor = totals.containsKey(today) ? today : previous(today);
    var streak = 0;
    while (totals.containsKey(cursor)) {
      streak++;
      cursor = previous(cursor);
    }
    return StudyActivity(
      streak: streak,
      days: [
        for (var offset = 6; offset >= 0; offset--)
          (() {
            final date = DateTime(today.year, today.month, today.day - offset);
            final total = totals[date] ?? [0, 0, 0];
            return StudyActivityDay(date: date, answered: total[0],
              correct: total[1], seconds: total[2]);
          })(),
      ],
    );
  }
}
