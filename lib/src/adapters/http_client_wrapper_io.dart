import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../controller/floating_devtools_controller.dart';
import 'network_logger.dart';

/// Wraps a `dart:io` [HttpClient] to automatically capture outgoing HTTP
/// requests, responses, headers, bodies, and errors into
/// [FloatingDevToolsController].
///
/// Can be used directly with `IOClient` from `package:http` or installed
/// globally via [DevToolsHttpOverrides]:
/// ```dart
/// HttpOverrides.global = DevToolsHttpOverrides(devToolsController);
/// ```
class DevToolsHttpClientWrapper implements HttpClient {
  /// Creates a [DevToolsHttpClientWrapper].
  ///
  /// If [innerClient] is omitted, a default [HttpClient] instance is created.
  /// Request and response bodies larger than [maxBodyCaptureBytes] are
  /// truncated in memory to avoid excessive allocation.
  DevToolsHttpClientWrapper(
    FloatingDevToolsController controller, {
    HttpClient? innerClient,
    this.maxBodyCaptureBytes = 524288,
  }) : _inner = innerClient ?? HttpClient(),
       _logger = DevToolsNetworkLogger(controller);

  final HttpClient _inner;
  final DevToolsNetworkLogger _logger;

  /// Maximum number of body bytes buffered per request or response.
  final int maxBodyCaptureBytes;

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
  set authenticate(
    Future<bool> Function(Uri url, String scheme, String? realm)? f,
  ) => _inner.authenticate = f;

  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)?
    f,
  ) => _inner.authenticateProxy = f;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) => _inner.badCertificateCallback = callback;

  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    )?
    f,
  ) => _inner.connectionFactory = f;

  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;

  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;

  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addCredentials(url, realm, credentials);

  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addProxyCredentials(host, port, realm, credentials);

  @override
  void close({bool force = false}) => _inner.close(force: force);

  Future<HttpClientRequest> _wrapRequest(
    Future<HttpClientRequest> futureRequest,
  ) async {
    final request = await futureRequest;
    return _DevToolsHttpClientRequest(
      inner: request,
      logger: _logger,
      maxBodyCaptureBytes: maxBodyCaptureBytes,
    );
  }

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) => _wrapRequest(_inner.open(method, host, port, path));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _wrapRequest(_inner.openUrl(method, url));

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _wrapRequest(_inner.get(host, port, path));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _wrapRequest(_inner.getUrl(url));

  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _wrapRequest(_inner.post(host, port, path));

  @override
  Future<HttpClientRequest> postUrl(Uri url) =>
      _wrapRequest(_inner.postUrl(url));

  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _wrapRequest(_inner.put(host, port, path));

  @override
  Future<HttpClientRequest> putUrl(Uri url) => _wrapRequest(_inner.putUrl(url));

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _wrapRequest(_inner.delete(host, port, path));

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) =>
      _wrapRequest(_inner.deleteUrl(url));

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _wrapRequest(_inner.patch(host, port, path));

  @override
  Future<HttpClientRequest> patchUrl(Uri url) =>
      _wrapRequest(_inner.patchUrl(url));

  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _wrapRequest(_inner.head(host, port, path));

  @override
  Future<HttpClientRequest> headUrl(Uri url) =>
      _wrapRequest(_inner.headUrl(url));
}

/// Global [HttpOverrides] implementation that wraps created [HttpClient]
/// instances with [DevToolsHttpClientWrapper].
///
/// Enable globally in debug builds with a single line:
/// ```dart
/// HttpOverrides.global = DevToolsHttpOverrides(devToolsController);
/// ```
class DevToolsHttpOverrides extends HttpOverrides {
  /// Creates a [DevToolsHttpOverrides] bound to [controller].
  DevToolsHttpOverrides(this.controller, {this.maxBodyCaptureBytes = 524288});

  /// Target controller where intercepted requests are recorded.
  final FloatingDevToolsController controller;

  /// Maximum number of body bytes buffered per request or response.
  final int maxBodyCaptureBytes;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return DevToolsHttpClientWrapper(
      controller,
      innerClient: super.createHttpClient(context),
      maxBodyCaptureBytes: maxBodyCaptureBytes,
    );
  }
}

class _DevToolsHttpClientRequest implements HttpClientRequest {
  _DevToolsHttpClientRequest({
    required HttpClientRequest inner,
    required DevToolsNetworkLogger logger,
    required this.maxBodyCaptureBytes,
  }) : _inner = inner,
       _logger = logger;

  final HttpClientRequest _inner;
  final DevToolsNetworkLogger _logger;
  final int maxBodyCaptureBytes;
  final BytesBuilder _bodyBuffer = BytesBuilder(copy: false);
  bool _bodyTruncated = false;
  String? _logId;

  void _captureBytes(List<int> bytes) {
    if (_bodyTruncated || bytes.isEmpty) {
      return;
    }
    final remaining = maxBodyCaptureBytes - _bodyBuffer.length;
    if (remaining <= 0) {
      _bodyTruncated = true;
      return;
    }
    if (bytes.length > remaining) {
      _bodyBuffer.add(bytes.sublist(0, remaining));
      _bodyTruncated = true;
    } else {
      _bodyBuffer.add(bytes);
    }
  }

  void _captureString(String text) {
    if (text.isEmpty || _bodyTruncated) {
      return;
    }
    Encoding targetEncoding;
    try {
      targetEncoding = encoding;
    } on Object {
      targetEncoding = utf8;
    }
    _captureBytes(targetEncoding.encode(text));
  }

  String? _readCapturedBody() {
    if (_bodyBuffer.isEmpty) {
      return null;
    }
    final text = utf8.decode(_bodyBuffer.toBytes(), allowMalformed: true);
    return _bodyTruncated ? '$text\n...(truncated)' : text;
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
  Future<HttpClientResponse> get done => _inner.done;

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  String get method => _inner.method;

  @override
  Uri get uri => _inner.uri;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    if (_logId != null && exception != null) {
      _logger.onError(id: _logId, error: exception);
    }
    _inner.abort(exception, stackTrace);
  }

  @override
  void add(List<int> data) {
    _captureBytes(data);
    _inner.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) {
    return _inner.addStream(
      stream.map((chunk) {
        _captureBytes(chunk);
        return chunk;
      }),
    );
  }

  @override
  Future<void> flush() => _inner.flush();

  @override
  void write(Object? object) {
    final text = '$object';
    _captureString(text);
    _inner.write(object);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    final buffer = StringBuffer();
    var first = true;
    for (final item in objects) {
      if (!first) {
        buffer.write(separator);
      }
      buffer.write(item);
      first = false;
    }
    _captureString(buffer.toString());
    _inner.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    _captureString(String.fromCharCode(charCode));
    _inner.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) {
    _captureString('$object\n');
    _inner.writeln(object);
  }

  @override
  Future<HttpClientResponse> close() async {
    final logId = _logger.onRequest(
      method: _inner.method,
      uri: _inner.uri,
      headers: _headersToMap(_inner.headers),
      body: _readCapturedBody(),
    );
    _logId = logId;

    try {
      final response = await _inner.close();
      return _DevToolsHttpClientResponse(
        inner: response,
        logger: _logger,
        logId: logId,
        maxBodyCaptureBytes: maxBodyCaptureBytes,
      );
    } catch (error) {
      _logger.onError(id: logId, error: error);
      rethrow;
    }
  }
}

class _DevToolsHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _DevToolsHttpClientResponse({
    required HttpClientResponse inner,
    required DevToolsNetworkLogger logger,
    required String logId,
    required this.maxBodyCaptureBytes,
  }) : _inner = inner,
       _logger = logger,
       _logId = logId;

  final HttpClientResponse _inner;
  final DevToolsNetworkLogger _logger;
  final String _logId;
  final int maxBodyCaptureBytes;

  final BytesBuilder _bodyBuffer = BytesBuilder(copy: false);
  bool _bodyTruncated = false;
  bool _completed = false;

  void _captureChunk(List<int> chunk) {
    if (_bodyTruncated || chunk.isEmpty) {
      return;
    }
    final remaining = maxBodyCaptureBytes - _bodyBuffer.length;
    if (remaining <= 0) {
      _bodyTruncated = true;
      return;
    }
    if (chunk.length > remaining) {
      _bodyBuffer.add(chunk.sublist(0, remaining));
      _bodyTruncated = true;
    } else {
      _bodyBuffer.add(chunk);
    }
  }

  String? _readCapturedBody() {
    if (_bodyBuffer.isEmpty) {
      return null;
    }
    final text = utf8.decode(_bodyBuffer.toBytes(), allowMalformed: true);
    return _bodyTruncated ? '$text\n...(truncated)' : text;
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _inner.listen(
      (chunk) {
        _captureChunk(chunk);
        onData?.call(chunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_completed) {
          _completed = true;
          _logger.onError(
            id: _logId,
            error: error,
            statusCode: _inner.statusCode,
            headers: _headersToMap(_inner.headers),
            body: _readCapturedBody(),
          );
        }
        if (onError is void Function(Object, StackTrace)) {
          onError(error, stackTrace);
        } else if (onError is void Function(Object)) {
          onError(error);
        }
      },
      onDone: () {
        if (!_completed) {
          _completed = true;
          _logger.onResponse(
            id: _logId,
            statusCode: _inner.statusCode,
            headers: _headersToMap(_inner.headers),
            body: _readCapturedBody(),
          );
        }
        onDone?.call();
      },
      cancelOnError: cancelOnError,
    );
  }

  @override
  X509Certificate? get certificate => _inner.certificate;

  @override
  HttpClientResponseCompressionState get compressionState =>
      _inner.compressionState;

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
  Future<HttpClientResponse> redirect([
    String? method,
    Uri? url,
    bool? followLoops,
  ]) => _inner.redirect(method, url, followLoops);

  @override
  List<RedirectInfo> get redirects => _inner.redirects;

  @override
  int get statusCode => _inner.statusCode;
}

Map<String, dynamic> _headersToMap(HttpHeaders headers) {
  final map = <String, dynamic>{};
  headers.forEach((name, values) {
    map[name] = values.length == 1 ? values.first : values.join(', ');
  });
  return map;
}
