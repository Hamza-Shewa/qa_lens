import 'capture.dart';

/// Flags calls that look sent twice by mistake (design MASTER §8).
///
/// A call is a possible duplicate when it has the same method, full URL and
/// request body as the call directly before it (back to back, by start time)
/// and started within [window] of that call. Method, URL and body are
/// compared through [CapturedCall.requestFingerprint], a hash of the raw,
/// unmasked values, so calls that only look the same once masked
/// (`?phone=111`, `?phone=222`) are told apart. Calls without one (captures
/// saved before it existed) are compared on the values as shown.
///
/// A run is chained, so each repeat is measured from the one before it, not
/// from the first. An identical call with another call in between starts a
/// new run.
///
/// Every repeat gets `duplicateOf` (the first call's id) and every call in a
/// run of two or more gets `duplicateRun` (the run's size). Returns the calls
/// in their original order.
List<CapturedCall> markDuplicates(List<CapturedCall> calls, {Duration window = const Duration(seconds: 1)}) {
  final order = [...calls]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  final runs = <List<CapturedCall>>[];
  String? previousKey;

  for (final call in order) {
    final fingerprint = call.requestFingerprint;
    final key = fingerprint != null
        ? 'raw $fingerprint'
        : 'shown ${call.method.toUpperCase()} ${call.uri} ${call.requestBody ?? ''}';
    final run = runs.isEmpty ? null : runs.last;
    if (run != null && key == previousKey && call.startedAt.difference(run.last.startedAt) <= window) {
      run.add(call);
    } else {
      runs.add([call]);
    }
    previousKey = key;
  }

  final marked = <int, CapturedCall>{};
  for (final run in runs) {
    if (run.length < 2) continue;
    final first = run.first;
    marked[first.id] = first.markedDuplicate(run: run.length);
    for (final repeat in run.skip(1)) {
      marked[repeat.id] = repeat.markedDuplicate(of: first.id, run: run.length);
    }
  }
  return [for (final call in calls) marked[call.id] ?? call];
}
