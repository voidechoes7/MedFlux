import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';

class PeerSummary extends StatelessWidget {
  const PeerSummary({required this.item, super.key});
  final ItemContext item;
  static const levels = ['Very easy', 'Easy', 'Medium', 'Hard', 'Very hard'];
  @override
  Widget build(BuildContext context) {
    final level = item.level;
    final percent = item.percentage;
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 15, runSpacing: 6, children: [
        if (percent != null)
          Text('$percent% answered correctly', style: theme.textTheme.titleSmall),
        if (level != null)
          Text('Difficulty · ${levels[level - 1]}', style: theme.textTheme.titleSmall),
      ]),
      if (percent != null)
        Padding(padding: const EdgeInsets.symmetric(vertical: 7),
          child: LinearProgressIndicator(value: percent / 100,
            borderRadius: BorderRadius.circular(8), minHeight: 5)),
      Text('Q-Arena · historical data matched by item ID',
          style: theme.textTheme.bodySmall),
    ]);
  }
}
