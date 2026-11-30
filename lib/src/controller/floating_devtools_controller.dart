import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/console_log.dart';
import '../models/network_log.dart';

/// Controller that manages in-app network logs, console logs, error capturing,
/// and sensitive data redaction for [FloatingDevTools].
///
/// Uses bounded ring buffers ([maxNetworkLogs] and [maxConsoleLogs]) to prevent
/// unbounded memory growth during long debugging sessions.
class FloatingDevToolsController extends ChangeNotifier {
  /// Default keys redacted from logged headers and payloads.
  static const List<String> defaultRedactedKeys = <String>[
    'authorization',
    'cookie',
    'password',
    'token',
    'secret',
  ];

  /// Replacement string used for redacted sensitive values.
  static const String redactedPlaceholder = '***';

  /// Creates a [FloatingDevToolsController].
  ///
  /// [maxNetworkLogs] defaults to `100` and [maxConsoleLogs] defaults to `200`.
  /// [redactedKeys] defaults to [defaultRedactedKeys].
  ///
  /// When [retainUnmaskedLogs] is `true` (the default), raw network entries are
  /// kept internally alongside the redacted buffer solely to support the
  /// explicit unmasked cURL export option, and are evicted/cleared together
  /// with [networkLogs]. Set [retainUnmaskedLogs] to `false` to never retain
  /// unmasked values in memory.
  FloatingDevToolsController({
    this.maxNetworkLogs = 100,
    this.maxConsoleLogs = 200,
    List<String> redactedKeys = defaultRedactedKeys,
    this.retainUnmaskedLogs = true,
  }) : assert(maxNetworkLogs > 0, 'maxNetworkLogs must be greater than 0'),
       assert(maxConsoleLogs > 0, 'maxConsoleLogs must be greater than 0'),
       _redactedKeys = List<String>.unmodifiable(
         redactedKeys
             .map((key) => key.toLowerCase())
             .where((k) => k.isNotEmpty),
       );

  /// Maximum number of network logs retained in memory.
  final int maxNetworkLogs;

  /// Maximum number of console logs retained in memory.
  final int maxConsoleLogs;

  /// Whether unmasked network logs are retained internally for explicit
  /// unmasked cURL export.
  final bool retainUnmaskedLogs;

  List<String> _redactedKeys;
  final LinkedHashMap<String, NetworkLog> _networkLogs =
      LinkedHashMap<String, NetworkLog>();
  final Map<String, NetworkLog> _rawNetworkLogs = <String, NetworkLog>{};
  final ListQueue<ConsoleLog> _consoleLogs = ListQueue<ConsoleLog>();
  List<NetworkLog>? _cachedNetworkLogs;
  List<ConsoleLog>? _cachedConsoleLogs;

  final ValueNotifier<int> _unreadErrorNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> _networkRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> _consoleRevision = ValueNotifier<int>(0);
  bool _isCapturingFlutterErrors = false;
  FlutterExceptionHandler? _previousFlutterErrorHandler;
  FlutterExceptionHandler? _installedFlutterErrorHandler;

  /// Case-insensitive key fragments whose values are masked as `***`.
  List<String> get redactedKeys => _redactedKeys;

  /// Updates [redactedKeys] used to mask sensitive fields in subsequent logs.
  set redactedKeys(List<String> keys) {
    _redactedKeys = List<String>.unmodifiable(
      keys.map((key) => key.toLowerCase()).where((k) => k.isNotEmpty),
    );
  }

  /// Unmodifiable list of recorded network logs in chronological order
  /// (oldest first, newest last).
  List<NetworkLog> get networkLogs =>
      _cachedNetworkLogs ??= List<NetworkLog>.unmodifiable(_networkLogs.values);

  /// Unmodifiable list of recorded console logs in chronological order
  /// (oldest first, newest last).
  List<ConsoleLog> get consoleLogs =>
      _cachedConsoleLogs ??= List<ConsoleLog>.unmodifiable(_consoleLogs);

  /// Returns the redacted [NetworkLog] matching [id] in O(1), or `null` if
  /// not present.
  NetworkLog? getNetworkLogById(String id) => _networkLogs[id];

  /// Whether there are unread HTTP errors (`statusCode >= 400` or non-empty
  /// `errorMessage`) or unread [ConsoleLogLevel.error] logs.
  bool get hasUnreadErrors => _unreadErrorNotifier.value > 0;

  /// Number of unread error events since the last [markErrorsAsRead] call.
  int get unreadErrorCount => _unreadErrorNotifier.value;

  /// Granular [ValueListenable] that notifies only when [unreadErrorCount]
  /// changes, allowing the floating bubble badge to update without rebuilding
  /// the surrounding app tree.
  ValueListenable<int> get unreadErrorCountListenable => _unreadErrorNotifier;

  /// Granular [Listenable] that notifies only when [networkLogs] changes.
  Listenable get networkLogsListenable => _networkRevision;

  /// Granular [Listenable] that notifies only when [consoleLogs] changes.
  Listenable get consoleLogsListenable => _consoleRevision;

  /// Records a [NetworkLog] entry after redacting sensitive fields.
  ///
  /// If an entry with the same [NetworkLog.id] already exists in the buffer,
  /// it is updated in place (useful for updating a pending request when its
  /// response arrives). Otherwise it is appended and the oldest entry is
  /// evicted when [maxNetworkLogs] is exceeded.
  void logNetwork(NetworkLog log) {
    final redactedLog = redactNetworkLog(log);

    final previousLog = _networkLogs[redactedLog.id];
    if (previousLog != null) {
      _networkLogs[redactedLog.id] = redactedLog;

      if (!previousLog.isError && redactedLog.isError) {
        _unreadErrorNotifier.value += 1;
      }
    } else {
      if (_networkLogs.length >= maxNetworkLogs) {
        final oldestId = _networkLogs.keys.first;
        _networkLogs.remove(oldestId);
        _rawNetworkLogs.remove(oldestId);
      }
      _networkLogs[redactedLog.id] = redactedLog;

      if (redactedLog.isError) {
        _unreadErrorNotifier.value += 1;
      }
    }

    if (retainUnmaskedLogs) {
      _rawNetworkLogs[log.id] = log;
    }

    _cachedNetworkLogs = null;
    _networkRevision.value += 1;
    notifyListeners();
  }

  /// Returns the unmasked [NetworkLog] for [id] if [retainUnmaskedLogs] is
  /// enabled and the entry is still in the buffer, otherwise returns `null`.
  NetworkLog? getUnmaskedNetworkLog(String id) {
    if (!retainUnmaskedLogs) {
      return null;
    }
    return _rawNetworkLogs[id];
  }

  /// Records a console log entry with the given [message], [level], optional
  /// [stackTrace], and optional [timestamp].
  ///
  /// Evicts the oldest entry when [maxConsoleLogs] is exceeded.
  void logConsole(
    String message, {
    ConsoleLogLevel level = ConsoleLogLevel.info,
    StackTrace? stackTrace,
    DateTime? timestamp,
  }) {
    final entry = ConsoleLog(
      message: message,
      level: level,
      timestamp: timestamp,
      stackTrace: stackTrace,
    );

    if (_consoleLogs.length >= maxConsoleLogs) {
      _consoleLogs.removeFirst();
    }
    _consoleLogs.addLast(entry);

    if (level == ConsoleLogLevel.error) {
      _unreadErrorNotifier.value += 1;
    }

    _cachedConsoleLogs = null;
    _consoleRevision.value += 1;
    notifyListeners();
  }

  /// Clears all recorded network logs.
  void clearNetworkLogs() {
    if (_networkLogs.isEmpty && _rawNetworkLogs.isEmpty) {
      return;
    }
    _networkLogs.clear();
    _rawNetworkLogs.clear();
    _cachedNetworkLogs = null;
    if (_consoleLogs.isEmpty) {
      _unreadErrorNotifier.value = 0;
    }
    _networkRevision.value += 1;
    notifyListeners();
  }

  /// Clears all recorded console logs.
  void clearConsoleLogs() {
    if (_consoleLogs.isEmpty) {
      return;
    }
    _consoleLogs.clear();
    _cachedConsoleLogs = null;
    if (_networkLogs.isEmpty) {
      _unreadErrorNotifier.value = 0;
    }
    _consoleRevision.value += 1;
    notifyListeners();
  }

  /// Resets [unreadErrorCount] and [hasUnreadErrors] after the user inspects logs.
  void markErrorsAsRead() {
    if (_unreadErrorNotifier.value == 0) {
      return;
    }
    _unreadErrorNotifier.value = 0;
    notifyListeners();
  }

  /// Wraps [FlutterError.onError] to forward uncaught Flutter framework errors
  /// into [logConsole] at [ConsoleLogLevel.error] without overwriting any
  /// previously registered error handler.
  ///
  /// Calling this method multiple times on the same controller is a no-op.
  void captureFlutterErrors() {
    if (_isCapturingFlutterErrors) {
      return;
    }

    _previousFlutterErrorHandler = FlutterError.onError;
    void handler(FlutterErrorDetails details) {
      logConsole(
        details.exceptionAsString(),
        level: ConsoleLogLevel.error,
        stackTrace: details.stack,
      );
      _previousFlutterErrorHandler?.call(details);
    }

    _installedFlutterErrorHandler = handler;
    FlutterError.onError = handler;
    _isCapturingFlutterErrors = true;
  }

  /// Restores the original [FlutterError.onError] handler if it is still
  /// wrapped by this controller.
  void restoreFlutterErrors() {
    if (!_isCapturingFlutterErrors) {
      return;
    }

    if (identical(FlutterError.onError, _installedFlutterErrorHandler)) {
      FlutterError.onError = _previousFlutterErrorHandler;
    }
    _previousFlutterErrorHandler = null;
    _installedFlutterErrorHandler = null;
    _isCapturingFlutterErrors = false;
  }

  @override
  void dispose() {
    restoreFlutterErrors();
    _rawNetworkLogs.clear();
    _cachedNetworkLogs = null;
    _cachedConsoleLogs = null;
    _unreadErrorNotifier.dispose();
    _networkRevision.dispose();
    _consoleRevision.dispose();
    super.dispose();
  }

  /// Returns a copy of [log] with all keys matching [redactedKeys]
  /// (case-insensitive) replaced by [redactedPlaceholder].
  NetworkLog redactNetworkLog(NetworkLog log) {
    if (_redactedKeys.isEmpty) {
      return log;
    }

    return log.copyWith(
      requestHeaders: redactHeaders(log.requestHeaders),
      requestBody: redactBody(log.requestBody),
      responseHeaders: redactHeaders(log.responseHeaders),
      responseBody: redactBody(log.responseBody),
    );
  }

  /// Returns a copy of [headers] with sensitive keys replaced by
  /// [redactedPlaceholder].
  Map<String, dynamic>? redactHeaders(Map<String, dynamic>? headers) {
    if (headers == null) {
      return null;
    }

    final result = <String, dynamic>{};
    headers.forEach((key, value) {
      if (_isRedactedKey(key)) {
        result[key] = redactedPlaceholder;
      } else {
        result[key] = redactBody(value);
      }
    });
    return result;
  }

  /// Recursively redacts sensitive keys inside [value] (`Map`, `List`, or
  /// JSON-encoded `String`) using [redactedKeys].
  dynamic redactBody(dynamic value) {
    if (value == null) {
      return null;
    }

    if (value is Map) {
      final result = value is Map<String, dynamic>
          ? <String, dynamic>{}
          : <dynamic, dynamic>{};
      value.forEach((key, entryValue) {
        final keyString = key?.toString() ?? '';
        if (_isRedactedKey(keyString)) {
          result[key] = redactedPlaceholder;
        } else {
          result[key] = redactBody(entryValue);
        }
      });
      return result;
    }

    if (value is List) {
      return value.map(redactBody).toList(growable: false);
    }

    if (value is String) {
      final trimmed = value.trimLeft();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(value);
          if (decoded is Map || decoded is List) {
            return jsonEncode(redactBody(decoded));
          }
        } on FormatException {
          return value;
        }
      }
      return value;
    }

    return value;
  }

  bool _isRedactedKey(String key) {
    if (key.isEmpty || _redactedKeys.isEmpty) {
      return false;
    }
    final normalized = key.toLowerCase();
    for (final pattern in _redactedKeys) {
      if (normalized.contains(pattern)) {
        return true;
      }
    }
    return false;
  }
}
