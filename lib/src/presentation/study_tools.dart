import 'package:flutter/material.dart';

/// Reference intervals transcribed from NBME Laboratory Values, accessed
/// October 2026: https://www.nbme.org/laboratory-values/
const _labs = <(String, String, String)>[
  ('General chemistry', 'Sodium', '136–146 mEq/L'),
  ('General chemistry', 'Potassium', '3.5–5.0 mEq/L'),
  ('General chemistry', 'Chloride', '95–105 mEq/L'),
  ('General chemistry', 'Bicarbonate', '22–28 mEq/L'),
  ('General chemistry', 'Urea nitrogen (BUN)', '7–18 mg/dL'),
  ('General chemistry', 'Creatinine', '0.6–1.2 mg/dL'),
  ('General chemistry', 'Glucose (fasting)', '70–100 mg/dL'),
  ('General chemistry', 'Calcium', '8.4–10.2 mg/dL'),
  ('General chemistry', 'Magnesium', '1.5–2.0 mg/dL'),
  ('General chemistry', 'Phosphorus', '3.0–4.5 mg/dL'),
  ('Hepatic', 'ALT', '10–40 U/L'),
  ('Hepatic', 'AST', '12–38 U/L'),
  ('Hepatic', 'Alkaline phosphatase', '25–100 U/L'),
  ('Hepatic', 'Total bilirubin', '0.1–1.0 mg/dL'),
  ('Hepatic', 'Albumin', '3.5–5.5 g/dL'),
  ('Other serum', 'Lipase', '13–60 U/L'),
  ('Other serum', 'Osmolality', '275–295 mOsmol/kg H₂O'),
  ('Other serum', 'Troponin I', '≤0.04 ng/mL'),
  ('Endocrine', 'TSH', '0.4–4.0 μU/mL'),
  ('Endocrine', 'Free T4', '0.9–1.7 ng/dL'),
];

Future<void> showStudyTools(BuildContext context) => showModalBottomSheet<void>(
  context: context, isScrollControlled: true,
  builder: (_) => const _StudyToolsSheet(),
);

class _StudyToolsSheet extends StatefulWidget {
  const _StudyToolsSheet();

  @override
  State<_StudyToolsSheet> createState() => _StudyToolsSheetState();
}

class _StudyToolsSheetState extends State<_StudyToolsSheet> {
  bool _calculator = false;
  String _query = '';
  String _display = '0';
  double? _left;
  String? _operation;
  bool _fresh = false;

  void _press(String key) {
    setState(() {
      if (key == 'C') {
        _display = '0'; _left = null; _operation = null; _fresh = false;
      } else if (key == '±') {
        if (_display != '0') {
          _display = _display.startsWith('-')
              ? _display.substring(1) : '-$_display';
        }
      } else if (key == '%') {
        _display = _format((double.tryParse(_display) ?? 0) / 100);
      } else if ('+-×÷'.contains(key) && key.length == 1) {
        _left = double.tryParse(_display);
        _operation = key;
        _fresh = true;
      } else if (key == '=') {
        final right = double.tryParse(_display);
        if (_left != null && right != null) {
          final value = switch (_operation) {
            '+' => _left! + right,
            '-' => _left! - right,
            '×' => _left! * right,
            '÷' => right == 0 ? double.nan : _left! / right,
            _ => right,
          };
          _display = value.isFinite ? _format(value) : 'Error';
          _left = null; _operation = null; _fresh = true;
        }
      } else if (RegExp(r'^[0-9.]$').hasMatch(key)) {
        if (_fresh || _display == 'Error') {
          _display = '0'; _fresh = false;
        }
        if (key == '.' && _display.contains('.')) return;
        if (_display.length >= 16) return;
        _display = _display == '0' && key != '.' ? key : '$_display$key';
      }
    });
  }

  String _format(double value) {
    final short = value.toStringAsPrecision(10);
    if (short.contains('e')) return short;
    return short.contains('.') ? short.replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '') : short;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final matches = _labs.where((row) =>
      '${row.$1} ${row.$2} ${row.$3}'.toLowerCase()
        .contains(_query.toLowerCase())).toList();
    return SafeArea(child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(height: MediaQuery.sizeOf(context).height * .82,
        child: Column(children: [
          const SizedBox(height: 12),
          Container(width: 39, height: 4, decoration: BoxDecoration(
            color: scheme.outlineVariant,
            borderRadius: BorderRadius.circular(4))),
          const SizedBox(height: 18),
          Text('Study tools', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 15),
          SegmentedButton<bool>(segments: const [
            ButtonSegment(value: false, label: Text('Lab values'),
              icon: Icon(Icons.biotech_outlined)),
            ButtonSegment(value: true, label: Text('Calculator'),
              icon: Icon(Icons.calculate_outlined)),
          ], selected: {_calculator},
            onSelectionChanged: (values) => setState(() =>
              _calculator = values.single)),
          const SizedBox(height: 15),
          if (!_calculator) ...[
            Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(onChanged: (value) => setState(() =>
                _query = value), decoration: const InputDecoration(
                  labelText: 'Search lab values',
                  prefixIcon: Icon(Icons.search_rounded)))),
            const SizedBox(height: 8),
            Expanded(child: ListView(children: [
              for (final row in matches)
                ListTile(title: Text(row.$2), subtitle: Text(row.$1),
                  trailing: Text(row.$3, style: TextStyle(
                    color: scheme.primary, fontWeight: FontWeight.w600))),
            ])),
            const Padding(padding: EdgeInsets.all(13),
              child: Text('Source: NBME Laboratory Values · nbme.org/laboratory-values/',
                textAlign: TextAlign.center)),
          ] else Expanded(child: Padding(
            padding: const EdgeInsets.all(20), child: Column(children: [
              Align(alignment: Alignment.centerRight,
                child: Text(_display, maxLines: 1,
                  style: Theme.of(context).textTheme.displaySmall)),
              const SizedBox(height: 18),
              for (final row in const [
                ['C', '±', '%', '÷'], ['7', '8', '9', '×'],
                ['4', '5', '6', '-'], ['1', '2', '3', '+'],
                ['0', '.', '='],
              ])
                Expanded(child: Row(children: [
                  for (final key in row)
                    Expanded(child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: FilledButton.tonal(onPressed: () => _press(key),
                        child: Text(key, style: const TextStyle(fontSize: 23))))),
                ])),
            ]))),
        ]))),
    );
  }
}
