import 'package:flutter_test/flutter_test.dart';
import 'package:inspection_reports/data/cern_safety_rules.dart';

void main() {
  test('CERN rule list: rules and pre-2006 codes only, every domain known', () {
    final codes = {for (final d in cernSafetyDomains) d.code};
    expect(
      cernSafetyRules.where((r) => r.type == 'SR').map((r) => r.reference),
      containsAll(['SR-SO', 'SR-SIM', 'SR-C', 'SR-M', 'SR-NIR', 'SR-WS']),
    );
    expect(cernSafetyRules.map((r) => r.reference), contains('Code C-1'));
    for (final r in cernSafetyRules) {
      expect(
        ['SR', 'GSI', 'SSI', 'Code', 'IS', 'NS'],
        contains(r.type),
        reason: r.label,
      );
      expect(r.domains, isNotEmpty, reason: r.label);
      expect(codes, containsAll(r.domains), reason: r.label);
      expect(r.label.toUpperCase(), isNot(contains('OBSOLETE')));
    }
    final labels = cernSafetyRules.map((r) => r.label).toList();
    expect(labels.toSet().length, labels.length, reason: 'labels are unique');
  });
}
