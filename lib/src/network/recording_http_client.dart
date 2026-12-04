import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'call_record.dart';

/// Wraps the app's [HttpClient] so every request made through it is recorded
/// in [log]. Everything else is passed through unchanged.
class RecordingHttpClient implements HttpClient {
  RecordingHttpClient(this._inner, this.log);

  final HttpClient _inner;
  final CallLog log;

  /// The call is recorded before the connection is opened, so a call still
  /// connecting shows as pending, a connect failure belongs to the screen it
  /// started on, and the time includes DNS, connect and TLS. A call that
  /// fails while connecting never gets a request object, so it is recorded
  /// from what the app asked for.
  Future<HttpClientRequest> _wrap(String method, Uri url, Future<HttpClientRequest> Function() open) {
    final record = log.start(method.toUpperCase(), url);
    final Future<HttpClientRequest> opening;
    try {
      opening = open();
    } catch (error) {
      // Thrown before any connection, such as an unsupported scheme.
      record.markError(error);
      rethrow;
    }
    return opening.then(
      (request) => RecordingHttpClientRequest(request, record),
      onError: (Object error, StackTrace stack) {
        record.markError(error);
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  /// The URL that `open(method, host, port, path)` asks for. [path] may carry
  /// a query and a fragment (`/y?token=x`): they are split off as
  /// dart:io's own client does, so the query is read and masked as one.
  static Uri _url(String host, int port, String path) {
    final hash = path.indexOf('#');
    final beforeHash = hash < 0 ? path : path.substring(0, hash);
    final question = beforeHash.indexOf('?');
    return Uri(
      scheme: 'http',
      host: host,
      port: port,
      path: question < 0 ? beforeHash : beforeHash.substring(0, question),
      query: question < 0 ? null : beforeHash.substring(question + 1),
    );
  }

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) =>
      _wrap(method, _url(host, port, path), () => _inner.open(method, host, port, path));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _wrap(method, url, () => _inner.openUrl(method, url));

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _wrap('GET', _url(host, port, path), () => _inner.get(host, port, path));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _wrap('GET', url, () => _inner.getUrl(url));

  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _wrap('POST', _url(host, port, path), () => _inner.post(host, port, path));

  @override
  Future<HttpClientRequest> postUrl(Uri url) => _wrap('POST', url, () => _inner.postUrl(url));

  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _wrap('PUT', _url(host, port, path), () => _inner.put(host, port, path));

  @override
  Future<HttpClientRequest> putUrl(Uri url) => _wrap('PUT', url, () => _inner.putUrl(url));

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _wrap('DELETE', _url(host, port, path), () => _inner.delete(host, port, path));

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _wrap('DELETE', url, () => _inner.deleteUrl(url));

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _wrap('PATCH', _url(host, port, path), () => _inner.patch(host, port, path));

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _wrap('PATCH', url, () => _inner.patchUrl(url));

  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _wrap('HEAD', _url(host, port, path), () => _inner.head(host, port, path));

  @override
  Future<HttpClientRequest> headUrl(Uri url) => _wrap('HEAD', url, () => _inner.headUrl(url));

  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;

  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;

  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) => _inner.authenticate = f;

  @override
  set authenticateProxy(Future<bool> Function(String host, int port, String scheme, String? realm)? f) =>
      _inner.authenticateProxy = f;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);

  @override
  void addProxyCredentials(String host, int port, String realm, HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);

  @override
  set badCertificateCallback(bool Function(X509Certificate cert, String host, int port)? callback) =>
      _inner.badCertificateCallback = callback;

  @override
  set connectionFactory(Future<ConnectionTask<Socket>> Function(Uri url, String? proxyHost, int? proxyPort)? f) =>
      _inner.connectionFactory = f;

  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;

  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

/// Copies what the app writes into the request, then records the response.
class RecordingHttpClientRequest implements HttpClientRequest {
  RecordingHttpClientRequest(this._inner, this.record);

  final HttpClientRequest _inner;
  final CallRecord record;
  Future<HttpClientResponse>? _response;

  void _copy(List<int> bytes) => record.requestBody.add(bytes);

  @override
  void add(List<int> data) {
    _copy(data);
    _inner.add(data);
  }

  @override
  void write(Object? object) {
    final text = '$object';
    _copy(encoding.encode(text));
    _inner.write(text);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) => write(objects.join(separator));

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  Future<void> addStream(Stream<List<int>> stream) => _inner.addStream(
    stream.map((chunk) {
      _copy(chunk);
      return chunk;
    }),
  );

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _inner.addError(error, stackTrace);

  @override
  Future<void> flush() => _inner.flush();

  @override
  Future<HttpClientResponse> close() => _response ??= _send();

  Future<HttpClientResponse> _send() async {
    record
      ..requestHeaders = _headers(_inner.headers)
      ..requestContentType = _inner.headers.contentType?.mimeType;
    try {
      final response = await _inner.close();
      record
        ..statusCode = response.statusCode
        ..responseHeaders = _headers(response.headers)
        ..responseContentType = response.headers.contentType?.mimeType
        ..markResponse();
      return RecordingHttpClientResponse(response, record);
    } catch (error) {
      record.markError(error);
      rethrow;
    }
  }

  @override
  Future<HttpClientResponse> get done => _inner.done.then(
    (response) => response is RecordingHttpClientResponse ? response : RecordingHttpClientResponse(response, record),
  );

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    record.markError(exception ?? 'aborted');
    _inner.abort(exception, stackTrace);
  }

  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;

  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int value) => _inner.contentLength = value;

  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;

  @override
  bool get followRedirects => _inner.followRedirects;
  @override
  set followRedirects(bool value) => _inner.followRedirects = value;

  @override
  int get maxRedirects => _inner.maxRedirects;
  @override
  set maxRedirects(int value) => _inner.maxRedirects = value;

  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool value) => _inner.persistentConnection = value;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  List<Cookie> get cookies => _inner.cookies;

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  String get method => _inner.method;

  @override
  Uri get uri => _inner.uri;
}

/// Copies the body as the app reads it. The app's reading is not changed:
/// same chunks, same errors, same cancel.
class RecordingHttpClientResponse extends Stream<List<int>> implements HttpClientResponse {
  RecordingHttpClientResponse(this._inner, this.record);

  final HttpClientResponse _inner;
  final CallRecord record;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _inner
      .transform(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (chunk, sink) {
            record.responseBody.add(chunk);
            sink.add(chunk);
          },
          handleError: (error, stack, sink) {
            record.markError(error);
            sink.addError(error, stack);
          },
          handleDone: (sink) {
            if (record.error == null) record.markDone();
            sink.close();
          },
        ),
      )
      .listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  X509Certificate? get certificate => _inner.certificate;

  @override
  HttpClientResponseCompressionState get compressionState => _inner.compressionState;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  int get contentLength => _inner.contentLength;

  @override
  List<Cookie> get cookies => _inner.cookies;

  @override
  Future<Socket> detachSocket() => _inner.detachSocket();

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  bool get isRedirect => _inner.isRedirect;

  @override
  bool get persistentConnection => _inner.persistentConnection;

  @override
  String get reasonPhrase => _inner.reasonPhrase;

  @override
  Future<HttpClientResponse> redirect([String? method, Uri? url, bool? followLoops]) =>
      _inner.redirect(method, url, followLoops);

  @override
  List<RedirectInfo> get redirects => _inner.redirects;

  @override
  int get statusCode => _inner.statusCode;
}

Map<String, String> _headers(HttpHeaders headers) {
  final values = <String, String>{};
  headers.forEach((name, list) => values[name] = list.join(', '));
  return values;
}
