import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/network/call_record.dart';

/// Finding 20: image downloads, which are only counted, must not push the
/// app's API calls out of the call log.
void main() {
  List<String> apiPaths(CallLog log) => [
    for (final r in log.records)
      if (!r.isImage) r.uri.path,
  ];

  test('5 API calls then 400 images: all 5 API calls are kept', () {
    final log = CallLog();
    for (var i = 0; i < 5; i++) {
      log.start('GET', Uri.parse('https://qa/api/$i'));
    }
    for (var i = 0; i < 400; i++) {
      log.start('GET', Uri.parse('https://cdn/img/$i.png'));
    }

    expect(apiPaths(log), ['/api/0', '/api/1', '/api/2', '/api/3', '/api/4']);
    expect(log.records, hasLength(log.maxCalls), reason: 'the cap still bounds the memory used');
    expect(log.records.last.uri.path, '/img/399.png', reason: 'the newest image is kept');
    expect(log.records.where((r) => r.isImage).first.uri.path, '/img/105.png', reason: 'the oldest images go');
  });

  test('API calls mixed in with 400 images are all kept, in order', () {
    final log = CallLog();
    for (var i = 0; i < 400; i++) {
      log.start('GET', Uri.parse('https://cdn/img/$i.jpg'));
      if (i % 80 == 0) log.start('POST', Uri.parse('https://qa/api/$i'));
    }

    expect(apiPaths(log), ['/api/0', '/api/80', '/api/160', '/api/240', '/api/320']);
    expect(log.records, hasLength(300));
  });

  test('an image known only by its content type is evicted before API calls', () {
    final log = CallLog(maxCalls: 3);
    log.start('GET', Uri.parse('https://qa/api/a'));
    log.start('GET', Uri.parse('https://cdn/avatar?id=1')).responseContentType = 'image/jpeg';
    log.start('GET', Uri.parse('https://qa/api/b'));
    log.start('GET', Uri.parse('https://qa/api/c'));

    expect(log.records.map((r) => r.uri.path), ['/api/a', '/api/b', '/api/c']);
  });

  test('with no images left, the oldest call is dropped as before', () {
    final log = CallLog(maxCalls: 2);
    log.start('GET', Uri.parse('https://cdn/1.png'));
    log.start('GET', Uri.parse('https://qa/api/a'));
    log.start('GET', Uri.parse('https://qa/api/b'));
    log.start('GET', Uri.parse('https://qa/api/c'));

    expect(log.records.map((r) => r.uri.path), ['/api/b', '/api/c']);
  });
}
