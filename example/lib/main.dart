import 'package:floating_devtools/floating_devtools.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

void main() {
  final controller = FloatingDevToolsController()..captureFlutterErrors();
  runApp(FloatingDevToolsExampleApp(controller: controller));
}

/// Example application demonstrating `floating_devtools` integration.
class FloatingDevToolsExampleApp extends StatefulWidget {
  /// Creates the example app.
  const FloatingDevToolsExampleApp({super.key, required this.controller});

  /// Controller shared with [FloatingDevTools].
  final FloatingDevToolsController controller;

  @override
  State<FloatingDevToolsExampleApp> createState() =>
      _FloatingDevToolsExampleAppState();
}

class _FloatingDevToolsExampleAppState
    extends State<FloatingDevToolsExampleApp> {
  static const String _devBaseUrl = 'https://dev.api.id';
  static const String _stagingBaseUrl = 'https://staging.api.id';

  String _baseUrl = _devBaseUrl;
  late final InMemoryStorageAdapter _storageAdapter = InMemoryStorageAdapter(
    name: 'Demo Prefs',
    initialData: <String, Object?>{
      'has_seen_onboarding': true,
      'auth_token': 'secret_token_123',
      'max_retries': 3,
      'app_locale': 'id_ID',
      'feature_flags': <String>['fast_checkout', 'dark_header'],
    },
  );

  @override
  void dispose() {
    _storageAdapter.dispose();
    super.dispose();
  }

  void _toggleEnvironment() {
    setState(() {
      _baseUrl = _baseUrl == _devBaseUrl ? _stagingBaseUrl : _devBaseUrl;
    });
    widget.controller.logConsole(
      'Switched API environment to $_baseUrl',
      level: ConsoleLogLevel.info,
    );
  }

  void _simulateGetSuccess() {
    widget.controller.logNetwork(
      NetworkLog(
        method: 'GET',
        url: '$_baseUrl/v1/users/profile?include=roles',
        statusCode: 200,
        durationMs: 118,
        requestHeaders: const <String, dynamic>{
          'Accept': 'application/json',
          'X-Client': 'floating_devtools_example',
        },
        responseHeaders: const <String, dynamic>{
          'Content-Type': 'application/json',
          'Cache-Control': 'no-store',
        },
        responseBody: const <String, dynamic>{
          'status': 'ok',
          'data': <String, dynamic>{
            'id': 1024,
            'name': 'Raka Pratama',
            'email': 'raka@example.id',
            'preferences': <String, dynamic>{
              'theme': 'dark',
              'notifications': <String, dynamic>{'email': true, 'push': false},
            },
            'roles': <String>['developer', 'qa'],
          },
        },
      ),
    );
  }

  void _simulatePostUnauthorized() {
    widget.controller.logNetwork(
      NetworkLog(
        method: 'POST',
        url: '$_baseUrl/v1/auth/session',
        statusCode: 401,
        durationMs: 245,
        requestHeaders: const <String, dynamic>{
          'Authorization': 'Bearer secret_token_123',
          'Content-Type': 'application/json',
        },
        requestBody: const <String, dynamic>{
          'username': 'raka@example.id',
          'password': 'super_secret_password',
        },
        responseHeaders: const <String, dynamic>{
          'Content-Type': 'application/json',
          'WWW-Authenticate': 'Bearer error="invalid_token"',
        },
        responseBody: const <String, dynamic>{
          'error': 'unauthorized',
          'message': 'Access token expired or invalid.',
        },
      ),
    );
  }

  void _simulateServerError() {
    widget.controller.logNetwork(
      NetworkLog(
        method: 'GET',
        url: '$_baseUrl/v1/orders/checkout',
        statusCode: 500,
        durationMs: 612,
        requestHeaders: const <String, dynamic>{'Accept': 'application/json'},
        responseBody: const <String, dynamic>{
          'error': 'internal_server_error',
          'traceId': 'trace-9981-abc',
        },
        errorMessage: 'HTTP 500 Internal Server Error',
      ),
    );
  }

  void _simulateInfoLog() {
    widget.controller.logConsole(
      'User viewed dashboard on $_baseUrl',
      level: ConsoleLogLevel.info,
    );
  }

  void _simulateWarningLog() {
    widget.controller.logConsole(
      'Disk image cache reached 85% capacity',
      level: ConsoleLogLevel.warning,
    );
  }

  void _simulateFlutterError() {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: StateError('Simulated uncaught Flutter widget error'),
        stack: StackTrace.current,
        library: 'floating_devtools_example',
        context: ErrorDescription(
          'while pressing Simulate FlutterError button',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Floating DevTools Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      builder: (context, child) {
        return FloatingDevTools(
          controller: widget.controller,
          enabled: !kReleaseMode,
          actions: <DevAction>[
            DevAction(
              label: 'Switch API Environment',
              description: 'Toggle between $_devBaseUrl and $_stagingBaseUrl',
              icon: Icons.swap_horiz_rounded,
              onPressed: _toggleEnvironment,
            ),
            DevAction(
              label: 'Log Sample Info',
              description: 'Writes a quick diagnostic message to Console',
              icon: Icons.note_add_rounded,
              onPressed: _simulateInfoLog,
            ),
          ],
          storageAdapters: <DevStorageAdapter>[_storageAdapter],
          customTabs: <DevCustomTab>[
            DevCustomTab(
              title: 'Env',
              icon: Icons.dns_rounded,
              builder: (context) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Text(
                        'Active Base URL',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _baseUrl,
                        style: const TextStyle(
                          color: Color(0xFF64D2FF),
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          child: child,
        );
      },
      home: _DemoHomePage(
        baseUrl: _baseUrl,
        storageAdapter: _storageAdapter,
        onGetSuccess: _simulateGetSuccess,
        onPostUnauthorized: _simulatePostUnauthorized,
        onServerError: _simulateServerError,
        onInfoLog: _simulateInfoLog,
        onWarningLog: _simulateWarningLog,
        onFlutterError: _simulateFlutterError,
      ),
    );
  }
}

class _DemoHomePage extends StatelessWidget {
  const _DemoHomePage({
    required this.baseUrl,
    required this.storageAdapter,
    required this.onGetSuccess,
    required this.onPostUnauthorized,
    required this.onServerError,
    required this.onInfoLog,
    required this.onWarningLog,
    required this.onFlutterError,
  });

  final String baseUrl;
  final InMemoryStorageAdapter storageAdapter;
  final VoidCallback onGetSuccess;
  final VoidCallback onPostUnauthorized;
  final VoidCallback onServerError;
  final VoidCallback onInfoLog;
  final VoidCallback onWarningLog;
  final VoidCallback onFlutterError;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Floating DevTools Demo')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Current API Environment',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    baseUrl,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Tap the floating bug bubble -> Tools -> "Switch API Environment" to update this URL live.',
                  ),
                  const Divider(height: 20),
                  ListenableBuilder(
                    listenable: storageAdapter,
                    builder: (context, _) {
                      final seen =
                          storageAdapter.entries['has_seen_onboarding']
                              as bool? ??
                          false;
                      return Text(
                        'Onboarding status: ${seen ? 'Completed' : 'Pending (will show on next launch)'}',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Network Simulations',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: onGetSuccess,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Simulate GET 200 OK (Nested JSON)'),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: onPostUnauthorized,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Simulate POST 401 (Bearer Token Redaction)'),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: onServerError,
            icon: const Icon(Icons.error_outline),
            label: const Text('Simulate 500 Internal Server Error'),
          ),
          const SizedBox(height: 20),
          Text(
            'Console & Error Simulations',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onInfoLog,
            icon: const Icon(Icons.info_outline),
            label: const Text('Log Info'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onWarningLog,
            icon: const Icon(Icons.warning_amber_outlined),
            label: const Text('Log Warning'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onFlutterError,
            icon: const Icon(Icons.bug_report_outlined),
            label: const Text('Simulate FlutterError'),
          ),
        ],
      ),
    );
  }
}
