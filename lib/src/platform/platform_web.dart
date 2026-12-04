import '../data/memory_capture_repository.dart';
import '../domain/capture_repository.dart';
import '../network/call_record.dart';

/// The browser makes the requests, so there is no HttpClient to wrap.
const networkCaptureSupported = false;

void installNetworkCapture(CallLog log) {}

void uninstallNetworkCapture() {}

CaptureRepository defaultRepository() => MemoryCaptureRepository();
