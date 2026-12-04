/// What qa_lens can do on this platform: wrap `dart:io` HTTP clients and
/// keep captures on disk everywhere but the web.
library;

export 'platform_web.dart' if (dart.library.io) 'platform_io.dart';
