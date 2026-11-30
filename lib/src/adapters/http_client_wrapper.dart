/// HTTP client adapters for integrating `dart:io` `HttpClient`, `Dio`,
/// `package:http`, and custom networking layers with
/// `FloatingDevToolsController` without adding external dependencies.
library;

export 'http_client_wrapper_io.dart'
    if (dart.library.js_interop) 'http_client_wrapper_stub.dart'
    if (dart.library.html) 'http_client_wrapper_stub.dart';
export 'network_logger.dart';
