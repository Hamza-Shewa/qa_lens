import 'dart:async';
import 'dart:io';

import '../data/file_capture_repository.dart';
import '../domain/capture_repository.dart';
import '../network/call_record.dart';
import '../network/qa_http_overrides.dart';

const networkCaptureSupported = true;

QaHttpOverrides? _installed;

/// Wraps every `dart:io` HttpClient created from now on. Cheap to call on
/// every frame: it does nothing while qa_lens is still the global overrides,
/// and wraps again when the app has set its own since.
///
/// It reads the global overrides from the root zone, so an override an
/// `HttpOverrides.runZoned` scope set is never mistaken for a replacement.
void installNetworkCapture(CallLog log) {
  final installed = _installed;
  final global = Zone.root.run(() => HttpOverrides.current);
  if (installed != null && identical(global, installed) && identical(installed.log, log)) return;
  _installed = Zone.root.run(() => QaHttpOverrides.install(log));
}

void uninstallNetworkCapture() {
  final installed = _installed;
  if (installed != null) Zone.root.run(installed.uninstall);
  _installed = null;
}

CaptureRepository defaultRepository() => FileCaptureRepository();
