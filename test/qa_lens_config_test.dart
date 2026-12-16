import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/qa_lens.dart';

void main() {
  test('both report types are offered by default, PDF first', () {
    expect(const QaLensConfig().reportFormats, [ReportFormat.pdf, ReportFormat.html]);
  });

  test('turning one type off leaves only the other', () {
    expect(const QaLensConfig(htmlReport: false).reportFormats, [ReportFormat.pdf]);
    expect(const QaLensConfig(pdfReport: false).reportFormats, [ReportFormat.html]);
  });

  test('turning both off fails with a message saying what to set', () {
    // Not const, so the assertion runs when the test runs.
    // ignore: prefer_const_constructors
    expect(
      () => QaLensConfig(pdfReport: false, htmlReport: false),
      throwsA(isA<AssertionError>().having((e) => '${e.message}', 'message', contains('pdfReport or htmlReport'))),
    );
  });

  test('redaction is on by default', () {
    expect(const QaLensConfig().redact, isTrue);
  });

  test('the report departments are UAT, QA, Backend, FrontEnd and UI/UX unless the app gives its own', () {
    expect(const QaLensConfig().reportDepartments, ['UAT', 'QA', 'Backend', 'FrontEnd', 'UI/UX']);
    expect(const QaLensConfig(reportDepartments: ['QA', 'Mobile']).reportDepartments, ['QA', 'Mobile']);
    expect(const QaLensConfig(reportDepartments: ['QA']), isNot(const QaLensConfig()));
    expect(QaLens(reportDepartments: const ['Mobile'], child: const SizedBox()).config.reportDepartments, ['Mobile']);
  });

  test('an empty department list fails with a message saying what to set', () {
    // ignore: prefer_const_constructors
    expect(
      () => QaLensConfig(reportDepartments: const []),
      throwsA(isA<AssertionError>().having((e) => '${e.message}', 'message', contains('reportDepartments'))),
    );
  });
}
