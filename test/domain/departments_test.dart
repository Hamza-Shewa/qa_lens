import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/domain/departments.dart';

void main() {
  test('names are trimmed, blank ones dropped, and each kept once as first written', () {
    expect(departmentNames([' QA ', '', 'qa', 'Backend', '  ', 'QA']), ['QA', 'Backend']);
  });

  test('the same departments in another order or case are the same; a missing or extra one is not', () {
    expect(sameDepartments(['QA', 'Backend'], ['backend', 'QA']), isTrue);
    expect(sameDepartments([], []), isTrue);
    expect(sameDepartments(['QA'], ['QA', 'Backend']), isFalse);
    expect(sameDepartments(['QA', 'Backend'], ['QA']), isFalse);
  });
}
