/// Represents a single HTTP network request and its corresponding response or error.
class NetworkLog {
  /// Creates a [NetworkLog] entry.
  ///
  /// If [id] is omitted, a unique identifier is automatically generated.
  /// If [startTime] is omitted, [DateTime.now] is used.
  NetworkLog({
    String? id,
    required this.method,
    required this.url,
    this.statusCode,
    this.requestHeaders,
    this.requestBody,
    this.responseHeaders,
    this.responseBody,
    DateTime? startTime,
    this.durationMs,
    this.errorMessage,
  }) : id = id ?? _generateId(),
       startTime = startTime ?? DateTime.now();

  /// Unique identifier for this network log entry.
  final String id;

  /// HTTP method (for example, `GET`, `POST`, `PUT`, `DELETE`).
  final String method;

  /// Full request URL.
  final String url;

  /// HTTP response status code, or `null` if the request is pending or failed
  /// before receiving a response.
  final int? statusCode;

  /// HTTP request headers. Sensitive values may be redacted by the controller.
  final Map<String, dynamic>? requestHeaders;

  /// HTTP request payload. Maps and JSON strings may be redacted by the controller.
  final dynamic requestBody;

  /// HTTP response headers. Sensitive values may be redacted by the controller.
  final Map<String, dynamic>? responseHeaders;

  /// HTTP response payload. Maps and JSON strings may be redacted by the controller.
  final dynamic responseBody;

  /// Timestamp when the request started.
  final DateTime startTime;

  /// Total request duration in milliseconds, if completed.
  final int? durationMs;

  /// Error message if the request failed with an exception or network error.
  final String? errorMessage;

  /// Whether this log represents an error (HTTP status >= 400 or non-empty [errorMessage]).
  bool get isError =>
      (statusCode != null && statusCode! >= 400) ||
      (errorMessage != null && errorMessage!.isNotEmpty);

  /// Whether the request has not yet received a [statusCode] or [errorMessage].
  bool get isPending => statusCode == null && errorMessage == null;

  /// Creates a copy of this [NetworkLog] with the given fields replaced.
  NetworkLog copyWith({
    String? id,
    String? method,
    String? url,
    int? statusCode,
    Map<String, dynamic>? requestHeaders,
    dynamic requestBody,
    Map<String, dynamic>? responseHeaders,
    dynamic responseBody,
    DateTime? startTime,
    int? durationMs,
    String? errorMessage,
  }) {
    return NetworkLog(
      id: id ?? this.id,
      method: method ?? this.method,
      url: url ?? this.url,
      statusCode: statusCode ?? this.statusCode,
      requestHeaders: requestHeaders ?? this.requestHeaders,
      requestBody: requestBody ?? this.requestBody,
      responseHeaders: responseHeaders ?? this.responseHeaders,
      responseBody: responseBody ?? this.responseBody,
      startTime: startTime ?? this.startTime,
      durationMs: durationMs ?? this.durationMs,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

  static int _sequence = 0;

  static String _generateId() {
    _sequence += 1;
    return '${DateTime.now().microsecondsSinceEpoch}_$_sequence';
  }
}
