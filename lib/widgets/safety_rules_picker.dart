import 'package:material_ui/material_ui.dart';

import '../data/cern_safety_rules.dart';

/// "Safety rules/codes": CERN rules picked from a list (shown as removable
/// chips) plus a free-text field for other standards (IEC, EN, ISO...).
class SafetyRulesPicker extends StatefulWidget {
  const SafetyRulesPicker({
    super.key,
    required this.selected,
    required this.otherController,
    required this.onChanged,
  });

  /// Picked rules as "REF – Title" labels; edited in place.
  final List<String> selected;
  final TextEditingController otherController;
  final VoidCallback onChanged;

  @override
  State<SafetyRulesPicker> createState() => _SafetyRulesPickerState();
}

class _SafetyRulesPickerState extends State<SafetyRulesPicker> {
  String? _domain; // null = all domains
  int _ruleFieldGeneration = 0; // bumps to reset the rule dropdown

  List<SafetyRule> get _available => cernSafetyRules
      .where((r) => _domain == null || r.domains.contains(_domain))
      .where((r) => !widget.selected.contains(r.label))
      .toList();

  void _add(SafetyRule? rule) {
    if (rule == null) return;
    setState(() {
      if (!widget.selected.contains(rule.label)) {
        widget.selected.add(rule.label);
      }
      _ruleFieldGeneration++;
    });
    widget.onChanged();
  }

  void _remove(String label) {
    setState(() => widget.selected.remove(label));
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final available = _available;
    return InputDecorator(
      decoration: const InputDecoration(
        labelText: 'Safety rules/codes',
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.fromLTRB(12, 20, 12, 12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.selected.isEmpty)
            Text(
              'No CERN rule selected yet.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final label in widget.selected)
                    Chip(
                      label: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth - 72,
                        ),
                        child: Text(label, overflow: TextOverflow.ellipsis),
                      ),
                      onDeleted: () => _remove(label),
                      deleteButtonTooltipMessage: 'Remove $label',
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String?>(
                  initialValue: _domain,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Domain',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All domains'),
                    ),
                    for (final d in cernSafetyDomains)
                      DropdownMenuItem<String?>(
                        value: d.code,
                        child: Text(d.label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _domain = v;
                    _ruleFieldGeneration++;
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<SafetyRule>(
                  key: ValueKey('rule-$_ruleFieldGeneration'),
                  isExpanded: true,
                  itemHeight: null,
                  menuMaxHeight: 480,
                  decoration: const InputDecoration(
                    labelText: 'Add a CERN rule',
                    border: OutlineInputBorder(),
                  ),
                  hint: Text(available.isEmpty ? 'All added' : 'Choose…'),
                  selectedItemBuilder: (_) => [
                    for (final r in available) Text(r.reference),
                  ],
                  items: [
                    for (final r in available)
                      DropdownMenuItem<SafetyRule>(
                        value: r,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            r.label,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                  ],
                  onChanged: available.isEmpty ? null : _add,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: widget.otherController,
            minLines: 1,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Other standards',
              hintText: 'e.g. IEC 60204-1, EN 1090',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}
