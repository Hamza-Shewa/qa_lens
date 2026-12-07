import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/domain/report_parties.dart';

void main() {
  const parties = ReportParties(
    from: ReportParty(name: 'Ramzi', department: 'QA'),
    to: ReportParty(name: 'يونس', department: 'Backend'),
  );

  test('a party reads as name and department', () {
    expect(parties.from.label, 'Ramzi · QA');
    expect(parties.to.label, 'يونس · Backend');
  });

  test('saved and read back as JSON', () {
    final read = ReportParties.fromJson(jsonDecode(jsonEncode(parties.toJson())));

    expect(read, parties);
  });

  test('anything that is not a whole From and To reads as nothing', () {
    for (final json in <Object?>[
      null,
      'Ramzi',
      <String, Object?>{},
      {'from': parties.from.toJson()},
      {
        'from': {'name': 'Ramzi'},
        'to': parties.to.toJson(),
      },
      {
        'from': {'name': ' ', 'department': 'QA'},
        'to': parties.to.toJson(),
      },
      {
        'from': {'name': 3, 'department': 'QA'},
        'to': parties.to.toJson(),
      },
    ]) {
      expect(ReportParties.fromJson(json), isNull, reason: '$json');
    }
  });

  test('names and departments are trimmed', () {
    const typed = ReportParty(name: '  Ramzi ', department: ' QA');

    expect(typed.trimmed, const ReportParty(name: 'Ramzi', department: 'QA'));
  });
}
