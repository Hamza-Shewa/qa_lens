import 'capture.dart';

/// Flags calls that look sent twice by mistake: the same method, URL and
/// request body again within [window] of the previous identical call.
///
/// Each run of identical calls is chained: a call counts as a repeat when it
/// starts within [window] of the previous call of the run, not of the first.
/// Every repeat gets `duplicateOf` (the first call's id) and every call in a
/// run of two or more gets `duplicateRun` (the run's size). Other calls in
/// between do not break a run, since screens often load several things at
/// once. Returns the calls in their original order.
List<CapturedCall> markDuplicates(List<CapturedCall> calls, {Duration window = const Duration(seconds: 1)}) {
  final order = [...calls]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  final runs = <List<CapturedCall>>[];
  final lastRunByKey = <String, List<CapturedCall>>{};

  for (final call in order) {
    final key = '${call.method.toUpperCase()} ${call.uri} ${call.requestBody ?? ''}';
    final run = lastRunByKey[key];
    if (run != null && call.startedAt.difference(run.last.startedAt) <= window) {
      run.add(call);
    } else {
      final started = [call];
      runs.add(started);
      lastRunByKey[key] = started;
    }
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
