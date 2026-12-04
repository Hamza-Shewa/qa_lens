import 'dart:io';

import 'call_record.dart';
import 'recording_http_client.dart';

/// Wraps every [HttpClient] the app creates (Dio, package:http, Chopper,
/// `NetworkImage`, ...) so its calls are recorded in [log].
///
/// The app's own overrides, often set to accept a QA server's self-signed
/// certificate, are kept: clients are created through [previous].
class QaHttpOverrides extends HttpOverrides {
  QaHttpOverrides(this.log, {this.previous});

  final CallLog log;
  final HttpOverrides? previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final prior = previous;
    // Run the previous overrides as the current ones, so an override that
    // calls `HttpClient()` itself gets a plain client, not this one again.
    final inner = prior == null
        ? super.createHttpClient(context)
        : HttpOverrides.runWithHttpOverrides(() => prior.createHttpClient(context), prior);
    // An app override that delegates to the overrides installed before it
    // can hand back a client an earlier QaHttpOverrides already wraps.
    // Wrapping it again would record every request twice.
    if (inner is RecordingHttpClient && identical(inner.log, log)) return inner;
    return RecordingHttpClient(inner, log);
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      previous?.findProxyFromEnvironment(url, environment) ?? super.findProxyFromEnvironment(url, environment);

  /// Installs the overrides, keeping whatever was installed before. Calling
  /// it again when they are still installed does nothing; when the app has
  /// replaced them since, the app's overrides are wrapped again.
  static QaHttpOverrides install(CallLog log) {
    final current = HttpOverrides.current;
    if (current is QaHttpOverrides && identical(current.log, log)) return current;
    final overrides = QaHttpOverrides(log, previous: current);
    HttpOverrides.global = overrides;
    return overrides;
  }

  /// Puts back the overrides that were there before [install], when these
  /// are still the installed ones.
  void uninstall() {
    if (identical(HttpOverrides.current, this)) HttpOverrides.global = previous;
  }
}
