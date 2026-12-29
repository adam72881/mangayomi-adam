import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_redact.dart';

void main() {
  test('diagnosis report redacts secrets and personal data', () {
    final report = redactDiagnosis(
      'Cookie: sid=abc\nAuthorization: Bearer tok123\n'
      'password=hunter2\nhttps://cdn.example/v?token=secret&x=1\n'
      'write to ada@example.com',
    );
    expect(report, isNot(contains('sid=abc')));
    expect(report, isNot(contains('tok123')));
    expect(report, isNot(contains('hunter2')));
    expect(report, isNot(contains('secret')));
    expect(report, isNot(contains('ada@example.com')));
    expect(report, contains('<redacted>'));
  });

  test('JS errors name the function and the line', () {
    final message = jsExtensionErrorMessage(
      sourceName: 'AnimeWorld',
      whileDoing: 'getPopular(1)',
      reported: 'TypeError: bad\n    at getPopular (source.js:42:3)',
    );
    expect(message, contains('getPopular'));
    expect(message, contains('line 42'));
    expect(message, isNot(contains('line 3')));
  });

  test('diagnosis export keeps the event and drops the cookie', () {
    final log = DiagnosisLog();
    log.add(
      DiagnosisEvent(kind: 'http', message: 'GET https://x -> 404 Cookie: a=b'),
    );
    expect(log.exportReport(), contains('404'));
    expect(log.exportReport(), isNot(contains('a=b')));
  });
}
