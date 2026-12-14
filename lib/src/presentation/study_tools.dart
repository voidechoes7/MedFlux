import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/domain/lab_reference.dart';

Future<void> showStudyTools(BuildContext context, {bool calculator = false}) =>
  showModalBottomSheet<void>(
    context: context, isScrollControlled: true, useSafeArea: true,
    builder: (_) => _StudyToolsSheet(calculator: calculator),
  );

class _StudyToolsSheet extends StatefulWidget {
  const _StudyToolsSheet({required this.calculator});
  final bool calculator;
  @override
  State<_StudyToolsSheet> createState() => _StudyToolsSheetState();
}

class _StudyToolsSheetState extends State<_StudyToolsSheet> {
  late bool _calculator = widget.calculator;
  String _query = '';
  String _section = 'All sections';
  String _display = '0';
  double? _left;
  String? _operation;
  bool _fresh = false;

  String _primarySection(LabReferenceValue row) {
    if (row.category == 'Hematology') return 'Hematologic';
    if (row.category != 'Fluids & urine') return 'Serum';
    return switch (row.section) {
      'Arterial blood gas, room air' => 'Arterial blood gases',
      'Cerebrospinal fluid' => 'Cerebrospinal fluid',
      'Urine' => 'Urine',
      _ => 'Body mass index',
    };
  }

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
        final current = double.tryParse(_display);
        if (_left != null && _operation != null && !_fresh && current != null) {
          final chained = switch (_operation) {
            '+' => _left! + current,
            '-' => _left! - current,
            '×' => _left! * current,
            '÷' => current == 0 ? double.nan : _left! / current,
            _ => current,
          };
          _display = chained.isFinite ? _format(chained) : 'Error';
          _left = chained.isFinite ? chained : null;
        } else {
          _left = current;
        }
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
    final matches = labReferenceValues.where((row) =>
      (_section == 'All sections' || _primarySection(row) == _section) &&
      row.matches(_query)).toList();
    final groups = <String, List<LabReferenceValue>>{};
    for (final row in matches) {
      groups.putIfAbsent('${_primarySection(row)} · ${row.section}',
        () => []).add(row);
    }
    return SizedBox(height: MediaQuery.sizeOf(context).height * .9,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 12, 8, 6),
            child: Row(children: [
              const Icon(Icons.medical_information_outlined),
              const SizedBox(width: 10),
              Expanded(child: Text('Exam tools',
                style: Theme.of(context).textTheme.titleLarge)),
              IconButton(tooltip: 'Close tools',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close)),
            ])),
          SegmentedButton<bool>(segments: const [
            ButtonSegment(value: false, label: Text('Lab values'),
              icon: Icon(Icons.biotech_outlined)),
            ButtonSegment(value: true, label: Text('Calculator'),
              icon: Icon(Icons.calculate_outlined)),
          ], selected: {_calculator},
            onSelectionChanged: (values) {
              FocusScope.of(context).unfocus();
              setState(() => _calculator = values.single);
            }),
          const SizedBox(height: 14),
          if (!_calculator) ...[
            Padding(padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  hintText: 'Search test, range or section',
                  prefixIcon: Icon(Icons.search_rounded)))),
            const SizedBox(height: 10),
            SizedBox(height: 43, child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              children: [
                for (final section in const ['All sections', 'Serum',
                  'Arterial blood gases', 'Cerebrospinal fluid',
                  'Hematologic', 'Urine', 'Body mass index'])
                  Padding(padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(label: Text(section),
                      selected: _section == section,
                      onSelected: (_) => setState(() => _section = section))),
              ])),
            Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: Row(children: [
                Expanded(child: Text('${matches.length} reference entries',
                  style: const TextStyle(fontSize: 12))),
                const SizedBox(width: 10),
                Flexible(child: Text('Conventional + SI', textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
              ])),
            Expanded(child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              children: [
                if (groups.isEmpty) const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No lab values match this search.')),
                for (final group in groups.entries) ...[
                  Padding(padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Text(group.key,
                      style: TextStyle(color: scheme.primary,
                        fontWeight: FontWeight.w700))),
                  for (final row in group.value)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      decoration: BoxDecoration(border: Border(bottom:
                        BorderSide(color: scheme.outlineVariant))),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(row.test, style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 7),
                          Row(crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Reference range', style: TextStyle(
                                    fontSize: 11, color: scheme.onSurfaceVariant)),
                                  const SizedBox(height: 3),
                                  Text(row.conventional),
                                ])),
                              const SizedBox(width: 16),
                              Expanded(child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('SI interval', style: TextStyle(
                                    fontSize: 11, color: scheme.onSurfaceVariant)),
                                  const SizedBox(height: 3),
                                  Text(row.si),
                                ])),
                            ]),
                        ])),
                ],
              ])),
            const Padding(padding: EdgeInsets.fromLTRB(18, 6, 18, 12),
              child: Text('NBME Laboratory Values · verified 23 Oct 2026\n'
                'nbme.org/laboratory-values/',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 11))),
          ] else Expanded(child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(children: [
              Align(alignment: Alignment.centerRight,
                child: Text(_operation == null ? 'Basic calculator'
                  : '${_left ?? 0} $_operation',
                  style: TextStyle(color: scheme.onSurfaceVariant))),
              Align(alignment: Alignment.centerRight,
                child: FittedBox(child: Text(_display,
                  style: Theme.of(context).textTheme.displayMedium))),
              const SizedBox(height: 18),
              for (final row in const [
                ['C', '±', '%', '÷'], ['7', '8', '9', '×'],
                ['4', '5', '6', '-'], ['1', '2', '3', '+'], ['0', '.', '='],
              ])
                Expanded(child: Row(children: [
                  for (final key in row)
                    Expanded(child: Padding(padding: const EdgeInsets.all(4),
                      child: FilledButton.tonal(onPressed: () => _press(key),
                        child: Text(key, style: const TextStyle(fontSize: 23))))),
                ])),
            ]))),
        ])));
  }
}
