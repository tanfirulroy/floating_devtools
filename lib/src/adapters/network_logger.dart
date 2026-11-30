import 'dart:async';

import '../controller/floating_devtools_controller.dart';
import '../models/network_log.dart';

/// Lightweight, dependency-free HTTP logger adapter for integrating any
/// networking library (such as `Dio`, `package:http`, or custom clients) with
/// [FloatingDevToolsController] in just a few lines of code.
///
/// Example with `Dio`:
/// ```dart
/// final logger = DevToolsNetworkLogger(devToolsController);
/// dio.interceptors.add(InterceptorsWrapper(
///   onRequest: (o, h) {
///     o.extra['_dtId'] = logger.onRequest(
///       method: o.method, uri: o.uri, headers: o.headers, body: o.data,
///     );
///     h.next(o);
///   },
///   onResponse: (r, h) {
///     logger.onResponse(
///       id: r.requestOptions.extra['_dtId'] as String?,
///       statusCode: r.statusCode, headers: r.headers.map, body: r.data,
///     );
///     h.next(r);
///   },
///   onError: (e, h) {
///     logger.onError(
///       id: e.requestOptions.extra['_dtId'] as String?,
///       statusCode: e.response?.statusCode, error: e.message ?? e,
///     );
///     h.next(e);
///   },
/// ));
/// ```
class DevToolsNetworkLogger {
  /// Creates a [DevToolsNetworkLogger] bound to [controller].
  DevToolsNetworkLogger(this.controller);

  /// Target controller where network events are recorded.
  final FloatingDevToolsController controller;

  final Map<String, _PendingRequest> _pendingRequests =
      <String, _PendingRequest>{};

  /// Records the start of an HTTP request and returns its generated log ID.
  ///
  /// Pass the returned ID into [onResponse] or [onError] so duration and
  /// request metadata are automatically linked.
  String onRequest({
    String? id,
    required String method,
    required Uri uri,
    Map<String, dynamic>? headers,
    dynamic body,
    DateTime? startTime,
  }) {
    final now = startTime ?? DateTime.now();
    final log = NetworkLog(
      id: id,
      method: method.toUpperCase(),
      url: uri.toString(),
      requestHeaders: headers,
      requestBody: body,
      startTime: now,
    );

    if (_pendingRequests.length >= controller.maxNetworkLogs * 2) {
      _pendingRequests.remove(_pendingRequests.keys.first);
    }
    _pendingRequests[log.id] = _PendingRequest(
      log: log,
      stopwatch: Stopwatch()..start(),
    );

    controller.logNetwork(log);
    return log.id;
  }

  /// Records a completed HTTP response.
  ///
  /// If [id] matches an active request started via [onRequest], its duration,
  /// method, URL, and request payload are preserved automatically.
  void onResponse({
    String? id,
    String? method,
    Uri? uri,
    int? statusCode,
    Map<String, dynamic>? headers,
    dynamic body,
    int? durationMs,
  }) {
    final pending = id != null ? _pendingRequests.remove(id) : null;
    if (pending != null) {
      pending.stopwatch.stop();
      controller.logNetwork(
        pending.log.copyWith(
          statusCode: statusCode,
          responseHeaders: headers,
          responseBody: body,
          durationMs: durationMs ?? pending.stopwatch.elapsedMilliseconds,
        ),
      );
      return;
    }

    if (method == null || uri == null) {
      return;
    }

    controller.logNetwork(
      NetworkLog(
        id: id,
        method: method.toUpperCase(),
        url: uri.toString(),
        statusCode: statusCode,
        responseHeaders: headers,
        responseBody: body,
        durationMs: durationMs,
      ),
    );
  }

  /// Records a failed HTTP request or transport exception.
  void onError({
    String? id,
    String? method,
    Uri? uri,
    required Object error,
    int? statusCode,
    Map<String, dynamic>? headers,
    dynamic body,
    int? durationMs,
  }) {
    final pending = id != null ? _pendingRequests.remove(id) : null;
    if (pending != null) {
      pending.stopwatch.stop();
      controller.logNetwork(
        pending.log.copyWith(
          statusCode: statusCode,
          responseHeaders: headers,
          responseBody: body,
          durationMs: durationMs ?? pending.stopwatch.elapsedMilliseconds,
          errorMessage: error.toString(),
        ),
      );
      return;
    }

    if (method == null || uri == null) {
      return;
    }

    controller.logNetwork(
      NetworkLog(
        id: id,
        method: method.toUpperCase(),
        url: uri.toString(),
        statusCode: statusCode,
        responseHeaders: headers,
        responseBody: body,
        durationMs: durationMs,
        errorMessage: error.toString(),
      ),
    );
  }

  /// Executes [execute] and automatically logs its request, response, or error.
  ///
  /// Useful for one-off wrappers around `package:http` calls:
  /// ```dart
  /// final res = await logger.trace(
  ///   method: 'GET',
  ///   uri: uri,
  ///   execute: () => http.get(uri),
  ///   statusCodeExtractor: (r) => r.statusCode,
  ///   responseHeadersExtractor: (r) => r.headers,
  ///   responseBodyExtractor: (r) => r.body,
  /// );
  /// ```
  Future<T> trace<T>({
    required String method,
    required Uri uri,
    Map<String, dynamic>? requestHeaders,
    dynamic requestBody,
    required Future<T> Function() execute,
    int? Function(T response)? statusCodeExtractor,
    Map<String, dynamic>? Function(T response)? responseHeadersExtractor,
    dynamic Function(T response)? responseBodyExtractor,
  }) async {
    final id = onRequest(
      method: method,
      uri: uri,
      headers: requestHeaders,
      body: requestBody,
    );

    try {
      final response = await execute();
      onResponse(
        id: id,
        statusCode: statusCodeExtractor?.call(response),
        headers: responseHeadersExtractor?.call(response),
        body: responseBodyExtractor?.call(response),
      );
      return response;
    } catch (error) {
      onError(id: id, error: error);
      rethrow;
    }
  }
}

class _PendingRequest {
  _PendingRequest({required this.log, required this.stopwatch});

  final NetworkLog log;
  final Stopwatch stopwatch;
}
