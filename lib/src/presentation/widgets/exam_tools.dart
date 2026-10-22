import 'package:flutter/material.dart';
import 'package:qynx_qbank/src/domain/lab_reference.dart';

Future<void> showLabReferenceSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const FractionallySizedBox(
        heightFactor: .94,
        child: _LabReferenceSheet(),
      ),
    );

Future<void> showExamCalculator(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => const _CalculatorDialog(),
    );

class _LabReferenceSheet extends StatefulWidget {
  const _LabReferenceSheet();

  @override
  State<_LabReferenceSheet> createState() => _LabReferenceSheetState();
}

class _LabReferenceSheetState extends State<_LabReferenceSheet> {
  final _search = TextEditingController();
  String? _category;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final values = searchLabReferenceValues(
      query: _search.text,
      category: _category,
    );
    return Material(
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 5,
            decoration: BoxDecoration(
              color: scheme.outlineVariant,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(Icons.science_outlined,
                      color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Laboratory reference values',
                          style: Theme.of(context).textTheme.titleLarge),
                      Text(
                        'Offline NBME study reference',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close lab values',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              autofocus: false,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search sodium, TSH, hemoglobin…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.clear_rounded),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: _category == null,
                  onSelected: (_) => setState(() => _category = null),
                ),
                const SizedBox(width: 8),
                for (final category in labReferenceCategories) ...[
                  ChoiceChip(
                    label: Text(category),
                    selected: _category == category,
                    onSelected: (_) => setState(() => _category = category),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const Divider(height: 20),
          Expanded(
            child: values.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(30),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.search_off_rounded,
                              size: 44, color: scheme.onSurfaceVariant),
                          const SizedBox(height: 10),
                          const Text('No matching laboratory value'),
                        ],
                      ),
                    ),
                  )
                : _LabValueList(values: values),
          ),
        ],
      ),
    );
  }
}

class _LabValueList extends StatelessWidget {
  const _LabValueList({required this.values});

  final List<LabReferenceValue> values;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      itemCount: values.length,
      itemBuilder: (context, index) {
        final value = values[index];
        final showSection =
            index == 0 || values[index - 1].section != value.section;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showSection)
              Padding(
                padding: EdgeInsets.fromLTRB(8, index == 0 ? 8 : 22, 8, 8),
                child: Text(
                  value.section.toUpperCase(),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .7,
                      ),
                ),
              ),
            _LabValueCard(value: value),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}

class _LabValueCard extends StatelessWidget {
  const _LabValueCard({required this.value});

  final LabReferenceValue value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value.test,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _RangeColumn(
                  label: 'CONVENTIONAL',
                  value: value.conventional,
                ),
              ),
              Container(
                width: 1,
                height: 42,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: scheme.outlineVariant,
              ),
              Expanded(
                child: _RangeColumn(label: 'SI UNITS', value: value.si),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RangeColumn extends StatelessWidget {
  const _RangeColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 3),
        Text(value, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

class _CalculatorDialog extends StatefulWidget {
  const _CalculatorDialog();

  @override
  State<_CalculatorDialog> createState() => _CalculatorDialogState();
}

class _CalculatorDialogState extends State<_CalculatorDialog> {
  String _display = '0';
  double? _stored;
  String? _operator;
  bool _replace = true;

  double get _current => double.tryParse(_display) ?? 0;

  void _digit(String value) {
    setState(() {
      if (_display == 'Error' || _replace) {
        _display = value == '.' ? '0.' : value;
        _replace = false;
      } else if (value == '.' && _display.contains('.')) {
        return;
      } else if (_display.length < 15) {
        _display += value;
      }
    });
  }

  void _clear() => setState(() {
        _display = '0';
        _stored = null;
        _operator = null;
        _replace = true;
      });

  void _backspace() => setState(() {
        if (_display == 'Error' || _replace) return;
        _display = _display.length <= 1
            ? '0'
            : _display.substring(0, _display.length - 1);
      });

  void _toggleSign() => setState(() {
        if (_display == '0' || _display == 'Error') return;
        _display = _display.startsWith('-')
            ? _display.substring(1)
            : '-$_display';
      });

  void _percent() => setState(() {
        if (_display == 'Error') return;
        _display = _format(_current / 100);
        _replace = true;
      });

  void _chooseOperator(String value) {
    setState(() {
      if (_display == 'Error') return;
      if (_stored != null && _operator != null && !_replace) {
        _display = _calculate(_stored!, _current, _operator!);
      }
      _stored = double.tryParse(_display);
      _operator = value;
      _replace = true;
    });
  }

  void _equals() {
    setState(() {
      if (_stored == null || _operator == null || _display == 'Error') return;
      _display = _calculate(_stored!, _current, _operator!);
      _stored = null;
      _operator = null;
      _replace = true;
    });
  }

  String _calculate(double left, double right, String operator) {
    final result = switch (operator) {
      '+' => left + right,
      '−' => left - right,
      '×' => left * right,
      '÷' => right == 0 ? double.nan : left / right,
      _ => right,
    };
    return result.isFinite ? _format(result) : 'Error';
  }

  String _format(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value
        .toStringAsPrecision(12)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              Row(
                children: [
                  Icon(Icons.calculate_outlined, color: scheme.primary),
                  const SizedBox(width: 10),
                  Text('Calculator',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Close calculator',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 96),
                alignment: Alignment.bottomRight,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _display,
                    style: Theme.of(context)
                        .textTheme
                        .displaySmall
                        ?.copyWith(color: scheme.primary),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _CalculatorRow(children: [
                _CalcButton(label: 'C', tone: _CalcTone.danger, onTap: _clear),
                _CalcButton(label: '⌫', tone: _CalcTone.danger, onTap: _backspace),
                _CalcButton(label: '%', tone: _CalcTone.operator, onTap: _percent),
                _CalcButton(label: '÷', tone: _CalcTone.operator, onTap: () => _chooseOperator('÷')),
              ]),
              _CalculatorRow(children: [
                _CalcButton(label: '7', onTap: () => _digit('7')),
                _CalcButton(label: '8', onTap: () => _digit('8')),
                _CalcButton(label: '9', onTap: () => _digit('9')),
                _CalcButton(label: '×', tone: _CalcTone.operator, onTap: () => _chooseOperator('×')),
              ]),
              _CalculatorRow(children: [
                _CalcButton(label: '4', onTap: () => _digit('4')),
                _CalcButton(label: '5', onTap: () => _digit('5')),
                _CalcButton(label: '6', onTap: () => _digit('6')),
                _CalcButton(label: '−', tone: _CalcTone.operator, onTap: () => _chooseOperator('−')),
              ]),
              _CalculatorRow(children: [
                _CalcButton(label: '1', onTap: () => _digit('1')),
                _CalcButton(label: '2', onTap: () => _digit('2')),
                _CalcButton(label: '3', onTap: () => _digit('3')),
                _CalcButton(label: '+', tone: _CalcTone.operator, onTap: () => _chooseOperator('+')),
              ]),
              _CalculatorRow(children: [
                _CalcButton(label: '+/−', onTap: _toggleSign),
                _CalcButton(label: '0', onTap: () => _digit('0')),
                _CalcButton(label: '.', onTap: () => _digit('.')),
                _CalcButton(label: '=', tone: _CalcTone.operator, onTap: _equals),
              ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CalculatorRow extends StatelessWidget {
  const _CalculatorRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Row(
          children: [
            for (var index = 0; index < children.length; index++) ...[
              Expanded(child: children[index]),
              if (index != children.length - 1) const SizedBox(width: 9),
            ],
          ],
        ),
      );
}

enum _CalcTone { normal, operator, danger }

class _CalcButton extends StatelessWidget {
  const _CalcButton({
    required this.label,
    required this.onTap,
    this.tone = _CalcTone.normal,
  });

  final String label;
  final VoidCallback onTap;
  final _CalcTone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = switch (tone) {
      _CalcTone.normal => scheme.surfaceContainerHigh,
      _CalcTone.operator => scheme.primary,
      _CalcTone.danger => scheme.errorContainer,
    };
    final foreground = switch (tone) {
      _CalcTone.normal => scheme.onSurface,
      _CalcTone.operator => scheme.onPrimary,
      _CalcTone.danger => scheme.onErrorContainer,
    };
    return SizedBox(
      height: 56,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: background,
          foregroundColor: foreground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
        child: Text(label,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      ),
    );
  }
}
