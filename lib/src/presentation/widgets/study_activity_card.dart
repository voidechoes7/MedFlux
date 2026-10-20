import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qynx_qbank/src/domain/study_activity.dart';

class StudyActivityCard extends StatelessWidget {
  const StudyActivityCard({required this.activity, required this.goal,
    required this.onEditGoal, super.key});
  final StudyActivity activity;
  final int goal;
  final VoidCallback onEditGoal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final today = activity.today;
    final reached = today.answered >= goal;
    final peak = activity.days.fold<int>(goal, (value, day) => max(value, day.answered));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Today’s goal', style: theme.textTheme.titleLarge)),
            TextButton(onPressed: onEditGoal, child: const Text('Edit goal')),
          ]),
          const SizedBox(height: 4),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('${today.answered} / $goal', style: theme.textTheme.headlineMedium),
            Text('scored answers', style: TextStyle(color: scheme.onSurfaceVariant)),
            if (reached) Icon(Icons.check_circle_rounded, color: scheme.primary, size: 22),
          ]),
          const SizedBox(height: 12),
          Semantics(label: 'Daily goal', value: '${today.answered} of $goal answers',
            child: LinearProgressIndicator(
              value: (today.answered / goal).clamp(0.0, 1.0),
              minHeight: 8, borderRadius: BorderRadius.circular(8))),
          const SizedBox(height: 10),
          Text(reached ? 'Goal reached. Review a difficult topic or take a break.'
            : '${goal - today.answered} more answers to reach today’s goal.',
            style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Wrap(spacing: 14, runSpacing: 8, children: [
            _Detail(icon: Icons.local_fire_department_outlined,
              text: '${activity.streak} day${activity.streak == 1 ? '' : 's'} in a row'),
            _Detail(icon: Icons.track_changes_rounded,
              text: today.answered == 0 ? 'No answers today' : '${(today.accuracy * 100).round()}% today'),
            _Detail(icon: Icons.schedule_rounded,
              text: '${(today.seconds / 60).round()} min answer time'),
          ]),
          const SizedBox(height: 22),
          Text('Last 7 days · ${activity.weekAnswered} answer${activity.weekAnswered == 1 ? '' : 's'}',
            style: theme.textTheme.titleSmall),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var index = 0; index < activity.days.length; index++)
              Expanded(child: _DayBar(day: activity.days[index], peak: peak,
                today: index == activity.days.length - 1)),
          ]),
          const SizedBox(height: 14),
          Text('All QBank packages · your local calendar · repeat answers count',
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
    const SizedBox(width: 5), Flexible(child: Text(text,
      style: Theme.of(context).textTheme.bodySmall)),
  ]);
}

class _DayBar extends StatelessWidget {
  const _DayBar({required this.day, required this.peak, required this.today});
  final StudyActivityDay day;
  final int peak;
  final bool today;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = '${DateFormat.yMMMd().format(day.date)}: ${day.answered} answers';
    return Tooltip(message: label, child: Semantics(label: label,
      child: ExcludeSemantics(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(children: [
          Text('${day.answered}', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          SizedBox(height: 46, child: Align(alignment: Alignment.bottomCenter,
            child: Container(
              height: max(4.0, 46 * day.answered / peak),
              width: 18,
              decoration: BoxDecoration(
                color: day.answered == 0 ? scheme.surfaceContainerHighest
                  : today ? scheme.primary : scheme.primary.withValues(alpha: .45),
                borderRadius: BorderRadius.circular(6)),
            ))),
          const SizedBox(height: 8),
          Text(DateFormat.E().format(day.date).substring(0, 1),
            style: TextStyle(fontSize: 11, fontWeight: today ? FontWeight.w800 : FontWeight.w500,
              color: today ? scheme.primary : scheme.onSurfaceVariant)),
        ]),
      )),
    ));
  }
}
