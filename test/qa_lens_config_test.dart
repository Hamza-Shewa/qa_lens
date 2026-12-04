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
}
