/// Severity level for a [ConsoleLog] entry.
enum ConsoleLogLevel {
  /// Informational log message.
  info,

  /// Warning log message indicating a potential issue.
  warning,

  /// Error log message indicating a failure or uncaught exception.
  error,
}

/// Represents a single in-app console or error log entry.
class ConsoleLog {
  /// Creates a [ConsoleLog] entry.
  ///
  /// If [timestamp] is omitted, [DateTime.now] is used.
  ConsoleLog({
    required this.message,
    this.level = ConsoleLogLevel.info,
    DateTime? timestamp,
    this.stackTrace,
  }) : timestamp = timestamp ?? DateTime.now();

  /// The logged message text.
  final String message;

  /// Severity level of the log entry.
  final ConsoleLogLevel level;

  /// Timestamp when the log entry was recorded.
  final DateTime timestamp;

  /// Optional stack trace associated with the log entry.
  final StackTrace? stackTrace;
}
