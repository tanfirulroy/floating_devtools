import 'dart:convert';
import 'dart:io';

import 'package:floating_devtools/floating_devtools.dart';
import 'package:floating_devtools/src/widgets/draggable_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FloatingDevToolsController', () {
    test('enforces default ring buffer limits (100 network, 200 console)', () {
      final controller = FloatingDevToolsController();
      addTearDown(controller.dispose);

      expect(controller.maxNetworkLogs, 100);
      expect(controller.maxConsoleLogs, 200);

      for (var i = 0; i < 120; i++) {
        controller.logNetwork(
          NetworkLog(
            id: 'net_$i',
            method: 'GET',
            url: 'https://example.com/items/$i',
            statusCode: 200,
          ),
        );
      }
      expect(controller.networkLogs.length, 100);
      expect(controller.networkLogs.first.id, 'net_20');
      expect(controller.networkLogs.last.id, 'net_119');

      for (var i = 0; i < 230; i++) {
        controller.logConsole('Log $i');
      }
      expect(controller.consoleLogs.length, 200);
      expect(controller.consoleLogs.first.message, 'Log 30');
      expect(controller.consoleLogs.last.message, 'Log 229');
    });

    test('enforces custom ring buffer limits and evicts oldest entries', () {
      final controller = FloatingDevToolsController(
        maxNetworkLogs: 3,
        maxConsoleLogs: 4,
      );
      addTearDown(controller.dispose);

      for (var i = 1; i <= 5; i++) {
        controller.logNetwork(
          NetworkLog(
            id: 'n$i',
            method: 'GET',
            url: 'https://example.com/$i',
            statusCode: 200,
          ),
        );
      }
      expect(controller.networkLogs.map((e) => e.id).toList(), <String>[
        'n3',
        'n4',
        'n5',
      ]);
      expect(controller.getUnmaskedNetworkLog('n1'), isNull);
      expect(controller.getUnmaskedNetworkLog('n5'), isNotNull);

      for (var i = 1; i <= 6; i++) {
        controller.logConsole('msg $i');
      }
      expect(controller.consoleLogs.map((e) => e.message).toList(), <String>[
        'msg 3',
        'msg 4',
        'msg 5',
        'msg 6',
      ]);
    });

    test('redacts custom redactedKeys and formats cURL command accurately', () {
      final controller = FloatingDevToolsController(
        redactedKeys: const <String>['api-key', 'Authorization', 'password'],
      );
      addTearDown(controller.dispose);

      final rawLog = NetworkLog(
        id: 'curl_1',
        method: 'post',
        url: "https://api.example.com/v1/login?note=it's",
        statusCode: 401,
        requestHeaders: const <String, dynamic>{
          'X-API-Key': 'raw_key_999',
          'Authorization': 'Bearer secret_token_123',
          'Content-Type': 'application/json',
        },
        requestBody: const <String, dynamic>{
          'username': 'raka',
          'Password': 'my_password',
        },
      );

      controller.logNetwork(rawLog);
      final maskedLog = controller.networkLogs.single;
      final maskedCurl = NetworkDetailView.buildCurlCommand(maskedLog);

      expect(
        maskedCurl,
        "curl -X POST 'https://api.example.com/v1/login?note=it'\\''s' \\\n"
        "  -H 'X-API-Key: ***' \\\n"
        "  -H 'Authorization: ***' \\\n"
        "  -H 'Content-Type: application/json' \\\n"
        "  -d '{\"username\":\"raka\",\"Password\":\"***\"}'",
      );

      final unmaskedCurl = NetworkDetailView.buildCurlCommand(
        controller.getUnmaskedNetworkLog('curl_1')!,
      );
      expect(unmaskedCurl, contains('Bearer secret_token_123'));
      expect(unmaskedCurl, contains('raw_key_999'));
      expect(unmaskedCurl, contains('my_password'));
    });

    test('redacts sensitive keys in headers, map bodies, and JSON bodies', () {
      final controller = FloatingDevToolsController();
      addTearDown(controller.dispose);

      expect(controller.redactedKeys, <String>[
        'authorization',
        'cookie',
        'password',
        'token',
        'secret',
      ]);

      controller.logNetwork(
        NetworkLog(
          method: 'POST',
          url: 'https://api.example.com/login',
          statusCode: 200,
          requestHeaders: <String, dynamic>{
            'Authorization': 'Bearer super-secret-jwt',
            'Cookie': 'session=abc',
            'Content-Type': 'application/json',
          },
          requestBody: <String, dynamic>{
            'username': 'alice',
            'password': 'my-password',
            'nested': <String, dynamic>{
              'refresh_token': 'tok_123',
              'client_secret': 'sec_456',
            },
          },
          responseBody: jsonEncode(<String, dynamic>{
            'access_token': 'xyz',
            'user': 'alice',
          }),
        ),
      );

      final logged = controller.networkLogs.single;
      expect(logged.requestHeaders!['Authorization'], '***');
      expect(logged.requestHeaders!['Cookie'], '***');
      expect(logged.requestHeaders!['Content-Type'], 'application/json');

      final body = logged.requestBody as Map<String, dynamic>;
      expect(body['username'], 'alice');
      expect(body['password'], '***');
      expect((body['nested'] as Map<String, dynamic>)['refresh_token'], '***');
      expect((body['nested'] as Map<String, dynamic>)['client_secret'], '***');

      final responseJson =
          jsonDecode(logged.responseBody as String) as Map<String, dynamic>;
      expect(responseJson['access_token'], '***');
      expect(responseJson['user'], 'alice');
    });

    test('clearNetworkLogs and clearConsoleLogs reset buffers', () {
      final controller = FloatingDevToolsController();
      addTearDown(controller.dispose);

      controller.logNetwork(
        NetworkLog(method: 'GET', url: 'https://example.com', statusCode: 500),
      );
      controller.logConsole('Oops', level: ConsoleLogLevel.error);

      expect(controller.hasUnreadErrors, isTrue);

      controller.clearNetworkLogs();
      expect(controller.networkLogs, isEmpty);
      expect(controller.consoleLogs, isNotEmpty);

      controller.clearConsoleLogs();
      expect(controller.consoleLogs, isEmpty);
      expect(controller.hasUnreadErrors, isFalse);
    });

    test(
      'captureFlutterErrors wraps previous handler without overwriting it',
      () {
        final previousHandler = FlutterError.onError;
        var previousCalled = false;
        FlutterErrorDetails? capturedByPrevious;

        FlutterError.onError = (FlutterErrorDetails details) {
          previousCalled = true;
          capturedByPrevious = details;
        };

        final controller = FloatingDevToolsController();
        try {
          controller.captureFlutterErrors();
          // Calling twice should be idempotent.
          controller.captureFlutterErrors();

          final errorDetails = FlutterErrorDetails(
            exception: StateError('Test framework error'),
            stack: StackTrace.current,
          );
          FlutterError.onError?.call(errorDetails);

          expect(previousCalled, isTrue);
          expect(capturedByPrevious, same(errorDetails));
          expect(controller.consoleLogs.length, 1);
          expect(controller.consoleLogs.first.level, ConsoleLogLevel.error);
          expect(
            controller.consoleLogs.first.message,
            contains('Test framework error'),
          );
        } finally {
          controller.dispose();
          FlutterError.onError = previousHandler;
        }
      },
    );
  });

  group('FloatingDevTools widget', () {
    testWidgets(
      'returns child directly without Stack, Overlay, or listeners when disabled',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        const childKey = Key('app-child');
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FloatingDevTools(
              controller: controller,
              enabled: false,
              child: const SizedBox(key: childKey),
            ),
          ),
        );

        expect(find.byKey(childKey), findsOneWidget);
        expect(find.byType(DraggableBubble), findsNothing);
        expect(find.byType(Stack), findsNothing);
        expect(find.byType(Overlay), findsNothing);
        expect(find.byIcon(Icons.bug_report_rounded), findsNothing);

        // Mutating controller should not trigger any error or rebuild issues.
        controller.logConsole('ignored', level: ConsoleLogLevel.error);
        await tester.pump();
      },
    );

    testWidgets(
      'does not rebuild wrapped child when logs arrive or modal toggles',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        var childBuilds = 0;
        final appChild = Builder(
          builder: (context) {
            childBuilds += 1;
            return const Text('Host App');
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            home: FloatingDevTools(controller: controller, child: appChild),
          ),
        );

        expect(childBuilds, 1);

        for (var i = 0; i < 20; i++) {
          controller.logNetwork(
            NetworkLog(
              method: 'GET',
              url: 'https://example.com/$i',
              statusCode: 200,
            ),
          );
          controller.logConsole('info $i', level: ConsoleLogLevel.info);
        }
        controller.logConsole('err', level: ConsoleLogLevel.error);
        await tester.pump();

        expect(childBuilds, 1);
        expect(find.text('1'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.bug_report_rounded));
        await tester.pumpAndSettle();
        expect(childBuilds, 1);
      },
    );

    testWidgets(
      'shows error badge, snaps to edge on drag, and opens InspectorModal with tabs',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        var actionExecuted = false;

        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) {
              return MediaQuery(
                data: const MediaQueryData(
                  size: Size(400, 800),
                  padding: EdgeInsets.only(top: 40, bottom: 20),
                ),
                child: FloatingDevTools(
                  controller: controller,
                  actions: <DevAction>[
                    DevAction(
                      label: 'Reset Cache',
                      description: 'Clears local state',
                      onPressed: () => actionExecuted = true,
                    ),
                  ],
                  customTabs: <DevCustomTab>[
                    DevCustomTab(
                      title: 'Env',
                      builder: (_) => const Center(child: Text('Staging Env')),
                    ),
                  ],
                  child: child,
                ),
              );
            },
            home: const Scaffold(body: Center(child: Text('Home Screen'))),
          ),
        );

        // Log an HTTP 500 error and verify red badge count appears.
        controller.logNetwork(
          NetworkLog(
            method: 'GET',
            url: 'https://api.example.com/fail',
            statusCode: 500,
          ),
        );
        await tester.pump();
        expect(find.text('1'), findsOneWidget);

        // Drag bubble toward left side and verify it snaps to the left safe edge.
        final bubbleFinder = find.byIcon(Icons.bug_report_rounded);
        expect(bubbleFinder, findsOneWidget);

        final initialCenter = tester.getCenter(bubbleFinder);
        expect(initialCenter.dx, greaterThan(200));

        await tester.drag(bubbleFinder, const Offset(-300, -100));
        await tester.pumpAndSettle();

        final snappedCenter = tester.getCenter(bubbleFinder);
        expect(snappedCenter.dx, lessThan(100));
        expect(snappedCenter.dy, greaterThanOrEqualTo(40 + 12));

        // Tap bubble to open InspectorModal.
        await tester.tap(bubbleFinder);
        await tester.pumpAndSettle();

        expect(controller.hasUnreadErrors, isFalse);
        expect(find.text('Floating DevTools'), findsOneWidget);
        expect(find.text('Network'), findsOneWidget);
        expect(find.text('Console'), findsOneWidget);
        expect(find.text('Tools'), findsOneWidget);
        expect(find.text('Storage'), findsOneWidget);
        expect(find.text('Env'), findsOneWidget);

        // Check Network log is visible (path and method badge), open detail,
        // and verify Copy cURL options menu works without a Navigator ancestor.
        expect(find.text('/fail'), findsOneWidget);
        expect(find.text('GET'), findsOneWidget);
        await tester.tap(find.text('/fail'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Copy cURL options'));
        await tester.pumpAndSettle();
        expect(find.text('Copy as cURL (Unmasked)'), findsOneWidget);
        await tester.tap(find.text('Copy as cURL (Unmasked)'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        await tester.tap(find.byTooltip('Back to list'));
        await tester.pumpAndSettle();

        // Switch to Tools tab and execute custom DevAction.
        await tester.tap(find.text('Tools'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset Cache'));
        await tester.pump();
        expect(actionExecuted, isTrue);

        // Switch to custom Env tab.
        await tester.tap(find.text('Env'));
        await tester.pumpAndSettle();
        expect(find.text('Staging Env'), findsOneWidget);

        // Close modal.
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Floating DevTools'), findsNothing);
      },
    );
  });

  group('NetworkTab & NetworkDetailView', () {
    testWidgets('filters by search query and status chips, and clears logs', (
      WidgetTester tester,
    ) async {
      final controller = FloatingDevToolsController();
      addTearDown(controller.dispose);

      controller
        ..logNetwork(
          NetworkLog(
            id: '1',
            method: 'GET',
            url: 'https://api.example.com/users',
            statusCode: 200,
            durationMs: 42,
          ),
        )
        ..logNetwork(
          NetworkLog(
            id: '2',
            method: 'POST',
            url: 'https://api.example.com/orders',
            statusCode: 302,
            durationMs: 85,
          ),
        )
        ..logNetwork(
          NetworkLog(
            id: '3',
            method: 'DELETE',
            url: 'https://api.example.com/orders/99',
            statusCode: 500,
            durationMs: 120,
          ),
        );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedBuilder(
              animation: controller,
              builder: (context, _) => NetworkTab(controller: controller),
            ),
          ),
        ),
      );

      expect(find.text('/users'), findsOneWidget);
      expect(find.text('/orders'), findsOneWidget);
      expect(find.text('/orders/99'), findsOneWidget);

      // Filter 2xx.
      await tester.tap(find.text('2xx'));
      await tester.pumpAndSettle();
      expect(find.text('/users'), findsOneWidget);
      expect(find.text('/orders'), findsNothing);
      expect(find.text('/orders/99'), findsNothing);

      // Filter 4xx/5xx.
      await tester.tap(find.text('4xx/5xx'));
      await tester.pumpAndSettle();
      expect(find.text('/users'), findsNothing);
      expect(find.text('/orders/99'), findsOneWidget);

      // Back to All and search by method.
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'POST');
      await tester.pumpAndSettle();
      expect(find.text('/orders'), findsOneWidget);
      expect(find.text('/users'), findsNothing);

      // Clear all logs.
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(controller.networkLogs, isEmpty);
      expect(find.text('No network requests recorded.'), findsOneWidget);
    });

    testWidgets(
      'displays Overview, Request, Response sub-tabs, JsonTreeViewer expand/collapse, and Copy as cURL',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        String? copiedClipboardText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                copiedClipboardText =
                    (call.arguments as Map<dynamic, dynamic>)['text']
                        as String?;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        controller.logNetwork(
          NetworkLog(
            id: 'req_1',
            method: 'POST',
            url: 'https://api.example.com/v1/auth?debug=true',
            statusCode: 201,
            durationMs: 134,
            requestHeaders: <String, dynamic>{
              'Authorization': 'Bearer secret-jwt-token',
              'Content-Type': 'application/json',
            },
            requestBody: <String, dynamic>{
              'email': 'dev@example.com',
              'password': 'hunter2',
            },
            responseHeaders: <String, dynamic>{'Set-Cookie': 'sid=xyz123'},
            responseBody: jsonEncode(<String, dynamic>{
              'user': <String, dynamic>{'id': 42, 'name': 'Alice'},
              'tags': <String>['admin', 'beta'],
              'access_token': 'live_tok_999',
            }),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: NetworkTab(controller: controller)),
          ),
        );

        // Open detail view.
        await tester.tap(find.text('/v1/auth?debug=true'));
        await tester.pumpAndSettle();

        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Request'), findsOneWidget);
        expect(find.text('Response'), findsOneWidget);

        // Copy masked cURL (default).
        await tester.tap(find.text('Copy as cURL'));
        await tester.pump();

        expect(find.text('Copied masked cURL to clipboard'), findsOneWidget);
        expect(copiedClipboardText, isNotNull);
        expect(
          copiedClipboardText,
          contains("curl -X POST 'https://api.example.com/v1/auth?debug=true'"),
        );
        expect(copiedClipboardText, contains('Authorization: ***'));
        expect(copiedClipboardText, contains('"password":"***"'));
        expect(copiedClipboardText, isNot(contains('secret-jwt-token')));
        expect(copiedClipboardText, isNot(contains('hunter2')));

        // Let toast timer finish.
        await tester.pump(const Duration(seconds: 3));
        expect(find.text('Copied masked cURL to clipboard'), findsNothing);

        // Copy unmasked cURL via dropdown menu.
        await tester.tap(find.byTooltip('Copy cURL options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy as cURL (Unmasked)'));
        await tester.pump();
        expect(copiedClipboardText, contains('secret-jwt-token'));
        expect(copiedClipboardText, contains('hunter2'));
        await tester.pump(const Duration(seconds: 3));

        // Switch to Request sub-tab and verify redaction in headers & JsonTreeViewer.
        await tester.tap(find.text('Request'));
        await tester.pumpAndSettle();
        expect(find.text('Authorization'), findsOneWidget);
        expect(find.text('***'), findsWidgets);

        // Switch to Response sub-tab and test JsonTreeViewer collapse/expand.
        await tester.tap(find.text('Response'));
        await tester.pumpAndSettle();
        expect(find.text('"Alice"'), findsOneWidget);
        expect(find.text('"***"'), findsOneWidget);

        // Collapse root or a nested node.
        await tester.tap(find.text('Collapse all'));
        await tester.pumpAndSettle();
        expect(find.text('"Alice"'), findsNothing);

        await tester.tap(find.text('Expand all'));
        await tester.pumpAndSettle();
        expect(find.text('"Alice"'), findsOneWidget);
      },
    );

    testWidgets('JsonTreeViewer falls back to plain text on invalid JSON', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: JsonTreeViewer(data: '<html><body>Not JSON</body></html>'),
          ),
        ),
      );

      expect(find.text('<html><body>Not JSON</body></html>'), findsOneWidget);
      expect(find.text('Expand all'), findsNothing);
    });
  });

  group('HTTP adapters', () {
    test(
      'DevToolsNetworkLogger links onRequest, onResponse, onError, and trace',
      () async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);
        final logger = DevToolsNetworkLogger(controller);

        final reqId = logger.onRequest(
          method: 'post',
          uri: Uri.parse('https://api.example.com/items'),
          headers: <String, dynamic>{'Authorization': 'Bearer abc'},
          body: <String, dynamic>{'token': '123', 'name': 'Widget'},
        );
        expect(controller.networkLogs.single.isPending, isTrue);

        logger.onResponse(
          id: reqId,
          statusCode: 201,
          headers: <String, dynamic>{'content-type': 'application/json'},
          body: <String, dynamic>{'ok': true},
        );
        expect(controller.networkLogs.length, 1);
        expect(controller.networkLogs.single.statusCode, 201);
        expect(
          controller.networkLogs.single.requestHeaders!['Authorization'],
          '***',
        );
        expect(controller.networkLogs.single.durationMs, isNotNull);

        await expectLater(
          () => logger.trace<String>(
            method: 'GET',
            uri: Uri.parse('https://api.example.com/broken'),
            execute: () async => throw StateError('socket closed'),
          ),
          throwsStateError,
        );
        expect(controller.networkLogs.length, 2);
        expect(controller.networkLogs.last.isError, isTrue);
        expect(
          controller.networkLogs.last.errorMessage,
          contains('socket closed'),
        );
      },
    );

    test(
      'DevToolsHttpClientWrapper captures live dart:io HttpClient traffic',
      () async {
        await HttpOverrides.runWithHttpOverrides(() async {
          final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          addTearDown(() => server.close(force: true));

          server.listen((HttpRequest request) async {
            final reqBody = await utf8.decoder.bind(request).join();
            request.response
              ..statusCode = HttpStatus.created
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode(<String, dynamic>{
                  'echo': reqBody,
                  'secret': 'server-secret',
                }),
              );
            await request.response.close();
          });

          final controller = FloatingDevToolsController();
          addTearDown(controller.dispose);
          final client = DevToolsHttpClientWrapper(controller);
          addTearDown(() => client.close(force: true));

          final uri = Uri.parse('http://127.0.0.1:${server.port}/submit');
          final request = await client.postUrl(uri);
          request.headers.set('Authorization', 'Bearer raw-token');
          request.write('{"password":"pw","hello":"world"}');

          final response = await request.close();
          final responseText = await utf8.decoder.bind(response).join();

          expect(response.statusCode, HttpStatus.created);
          expect(responseText, contains('server-secret'));

          expect(controller.networkLogs.length, 1);
          final log = controller.networkLogs.single;
          expect(log.method, 'POST');
          expect(log.statusCode, 201);
          expect(log.requestHeaders!['authorization'], '***');
          expect(jsonDecode(log.requestBody as String), <String, dynamic>{
            'password': '***',
            'hello': 'world',
          });
          expect(jsonDecode(log.responseBody as String)['secret'], '***');
          expect(log.durationMs, isNotNull);
        }, _RealHttpOverrides());
      },
    );
  });

  group('ConsoleTab & ToolsTab', () {
    testWidgets(
      'ConsoleTab filters by level and search, expands stackTrace, opens full detail, and copies log',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        String? copiedText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                copiedText =
                    (call.arguments as Map<dynamic, dynamic>)['text']
                        as String?;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        controller
          ..logConsole(
            'App initialized',
            level: ConsoleLogLevel.info,
            timestamp: DateTime(2026, 1, 1, 9, 5, 3),
          )
          ..logConsole(
            'Cache nearing limit',
            level: ConsoleLogLevel.warning,
            timestamp: DateTime(2026, 1, 1, 9, 5, 10),
          )
          ..logConsole(
            'Unhandled NullError',
            level: ConsoleLogLevel.error,
            timestamp: DateTime(2026, 1, 1, 9, 5, 22),
            stackTrace: StackTrace.fromString(
              '#0 main (package:app/main.dart:42:5)',
            ),
          );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AnimatedBuilder(
                animation: controller,
                builder: (context, _) => ConsoleTab(controller: controller),
              ),
            ),
          ),
        );

        // Compact HH:mm:ss timestamps and messages rendered.
        expect(find.text('09:05:03'), findsOneWidget);
        expect(find.text('App initialized'), findsOneWidget);
        expect(find.text('Cache nearing limit'), findsOneWidget);
        expect(find.text('Unhandled NullError'), findsOneWidget);

        // Filter by Warning.
        await tester.tap(find.text('Warning'));
        await tester.pumpAndSettle();
        expect(find.text('Cache nearing limit'), findsOneWidget);
        expect(find.text('App initialized'), findsNothing);
        expect(find.text('Unhandled NullError'), findsNothing);

        // Filter by Error and expand inline stack trace.
        await tester.tap(find.text('Error'));
        await tester.pumpAndSettle();
        expect(find.text('Unhandled NullError'), findsOneWidget);
        expect(find.text('#0 main (package:app/main.dart:42:5)'), findsNothing);

        await tester.tap(find.text('Stack trace'));
        await tester.pumpAndSettle();
        expect(
          find.text('#0 main (package:app/main.dart:42:5)'),
          findsOneWidget,
        );

        // Copy log to clipboard.
        await tester.tap(find.byTooltip('Copy log'));
        await tester.pump();
        expect(find.text('Copied log to clipboard'), findsOneWidget);
        expect(copiedText, contains('[ERROR] 09:05:22 Unhandled NullError'));
        expect(copiedText, contains('package:app/main.dart:42:5'));
        await tester.pump(const Duration(seconds: 3));

        // Open full detail panel.
        await tester.tap(find.byTooltip('View full log'));
        await tester.pumpAndSettle();
        expect(find.text('Full Stack Trace'), findsOneWidget);
        await tester.tap(find.byTooltip('Back to console'));
        await tester.pumpAndSettle();

        // Back to All and search text.
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'initialized');
        await tester.pumpAndSettle();
        expect(find.text('App initialized'), findsOneWidget);
        expect(find.text('Unhandled NullError'), findsNothing);

        // Clear logs.
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(controller.consoleLogs, isEmpty);
      },
    );

    testWidgets(
      'ToolsTab shows host Device & Screen Info (Light theme) and executes Quick Actions',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        tester.view.physicalSize = const Size(1030, 2287.5);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        var envSwitched = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: Brightness.light,
              platform: TargetPlatform.android,
            ),
            builder: (context, child) {
              return MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.25)),
                child: FloatingDevTools(
                  controller: controller,
                  actions: <DevAction>[
                    DevAction(
                      label: 'Switch to Staging',
                      description: 'Point API base URL to staging',
                      icon: Icons.swap_horiz_rounded,
                      onPressed: () => envSwitched = true,
                    ),
                  ],
                  child: child,
                ),
              );
            },
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        );

        // Open inspector and switch to Tools tab.
        await tester.tap(find.byIcon(Icons.bug_report_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tools'));
        await tester.pumpAndSettle();

        expect(find.text('Device & Screen Info'), findsOneWidget);
        expect(find.text('412 x 915'), findsOneWidget);
        expect(find.text('2.50'), findsOneWidget);
        expect(find.text('1.25x'), findsOneWidget);
        expect(find.text('Android'), findsOneWidget);
        expect(find.text('Light'), findsOneWidget);

        // Execute DevAction.
        expect(find.text('Switch to Staging'), findsOneWidget);
        expect(find.text('Point API base URL to staging'), findsOneWidget);
        await tester.tap(find.text('Switch to Staging'));
        await tester.pump();
        expect(envSwitched, isTrue);
      },
    );
  });

  group('Storage Explorer', () {
    test(
      'InMemoryStorageAdapter supports readAll, write, delete, and clear',
      () {
        final adapter = InMemoryStorageAdapter(
          name: 'Prefs',
          initialData: <String, Object?>{'onboarding_done': true, 'count': 1},
        );
        addTearDown(adapter.dispose);

        expect(adapter.name, 'Prefs');
        expect(adapter.readAll(), <String, Object?>{
          'onboarding_done': true,
          'count': 1,
        });

        adapter.write('onboarding_done', false);
        adapter.write('locale', 'id');
        expect(adapter.readAll()['onboarding_done'], isFalse);
        expect(adapter.readAll()['locale'], 'id');

        adapter.delete('count');
        expect(adapter.readAll().containsKey('count'), isFalse);

        adapter.clear();
        expect(adapter.readAll(), isEmpty);
      },
    );

    testWidgets(
      'StorageTab inspects, masks sensitive keys, toggles bool, edits/adds/deletes keys, switches stores, and clears inside MaterialApp.builder',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        final prefs = InMemoryStorageAdapter(
          name: 'Prefs',
          initialData: <String, Object?>{
            'has_seen_onboarding': true,
            'auth_token': 'secret_abc',
            'retry_count': 3,
          },
        );
        final cache = InMemoryStorageAdapter(
          name: 'Cache',
          initialData: <String, Object?>{'cached_user': 'Alice'},
        );
        addTearDown(() {
          prefs.dispose();
          cache.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) {
              return FloatingDevTools(
                controller: controller,
                storageAdapters: <DevStorageAdapter>[prefs, cache],
                child: child,
              );
            },
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        );

        // Open inspector and navigate to Storage tab.
        await tester.tap(find.byIcon(Icons.bug_report_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Storage'));
        await tester.pumpAndSettle();

        expect(find.text('has_seen_onboarding'), findsOneWidget);
        expect(find.text('auth_token'), findsOneWidget);
        expect(find.text('***'), findsOneWidget);
        expect(find.text('secret_abc'), findsNothing);

        // Reveal sensitive key value.
        await tester.tap(find.byTooltip('Reveal value'));
        await tester.pumpAndSettle();
        expect(find.text('secret_abc'), findsOneWidget);

        // Quick-toggle bool entry (has_seen_onboarding: true -> false).
        await tester.tap(find.byType(Switch));
        await tester.pump();
        expect(prefs.entries['has_seen_onboarding'], isFalse);
        await tester.pump(const Duration(seconds: 3));

        // Edit integer entry via inline editor.
        await tester.tap(find.text('retry_count'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '7');
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(prefs.entries['retry_count'], 7);
        await tester.pump(const Duration(seconds: 3));

        // Add new String entry.
        await tester.tap(find.byTooltip('Add key'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'theme_pref');
        await tester.enterText(find.byType(TextField).last, 'dark');
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(prefs.entries['theme_pref'], 'dark');
        await tester.pump(const Duration(seconds: 3));

        // Switch store to Cache and verify its contents.
        await tester.tap(find.text('Cache'));
        await tester.pumpAndSettle();
        expect(find.text('cached_user'), findsOneWidget);
        expect(find.text('Alice'), findsOneWidget);

        // Clear Cache store using inline confirmation (no Navigator dialog).
        await tester.tap(find.byTooltip('Clear store'));
        await tester.pumpAndSettle();
        expect(find.text('Clear all keys in this store?'), findsOneWidget);
        await tester.tap(find.text('Confirm'));
        await tester.pump();
        expect(cache.entries, isEmpty);
        expect(find.text('No storage keys found.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
      },
    );
  });

  group('Storage Explorer', () {
    test('InMemoryStorageAdapter supports readAll, write, delete, and clear', () {
      final adapter = InMemoryStorageAdapter(
        name: 'Prefs',
        initialData: <String, Object?>{'onboarding_done': true, 'count': 1},
      );
      addTearDown(adapter.dispose);

      expect(adapter.name, 'Prefs');
      expect(adapter.readAll(), <String, Object?>{
        'onboarding_done': true,
        'count': 1,
      });

      adapter.write('onboarding_done', false);
      adapter.write('locale', 'id');
      expect(adapter.readAll()['onboarding_done'], isFalse);
      expect(adapter.readAll()['locale'], 'id');

      adapter.delete('count');
      expect(adapter.readAll().containsKey('count'), isFalse);

      adapter.clear();
      expect(adapter.readAll(), isEmpty);
    });

    testWidgets(
      'StorageTab inspects, masks sensitive keys, toggles bool, edits/adds/deletes keys, switches stores, and clears inside MaterialApp.builder',
      (WidgetTester tester) async {
        final controller = FloatingDevToolsController();
        addTearDown(controller.dispose);

        final prefs = InMemoryStorageAdapter(
          name: 'Prefs',
          initialData: <String, Object?>{
            'has_seen_onboarding': true,
            'auth_token': 'secret_abc',
            'retry_count': 3,
          },
        );
        final cache = InMemoryStorageAdapter(
          name: 'Cache',
          initialData: <String, Object?>{'cached_user': 'Alice'},
        );
        addTearDown(() {
          prefs.dispose();
          cache.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) {
              return FloatingDevTools(
                controller: controller,
                storageAdapters: <DevStorageAdapter>[prefs, cache],
                child: child,
              );
            },
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        );

        // Open inspector and navigate to Storage tab.
        await tester.tap(find.byIcon(Icons.bug_report_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Storage'));
        await tester.pumpAndSettle();

        expect(find.text('has_seen_onboarding'), findsOneWidget);
        expect(find.text('auth_token'), findsOneWidget);
        expect(find.text('***'), findsOneWidget);
        expect(find.text('secret_abc'), findsNothing);

        // Reveal sensitive key value.
        await tester.tap(find.byTooltip('Reveal value'));
        await tester.pumpAndSettle();
        expect(find.text('secret_abc'), findsOneWidget);

        // Quick-toggle bool entry (has_seen_onboarding: true -> false).
        await tester.tap(find.byType(Switch));
        await tester.pump();
        expect(prefs.entries['has_seen_onboarding'], isFalse);
        await tester.pump(const Duration(seconds: 3));

        // Edit integer entry via inline editor.
        await tester.tap(find.text('retry_count'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '7');
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(prefs.entries['retry_count'], 7);
        await tester.pump(const Duration(seconds: 3));

        // Add new String entry.
        await tester.tap(find.byTooltip('Add key'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'theme_pref');
        await tester.enterText(find.byType(TextField).last, 'dark');
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(prefs.entries['theme_pref'], 'dark');
        await tester.pump(const Duration(seconds: 3));

        // Switch store to Cache and verify its contents.
        await tester.tap(find.text('Cache'));
        await tester.pumpAndSettle();
        expect(find.text('cached_user'), findsOneWidget);
        expect(find.text('Alice'), findsOneWidget);

        // Clear Cache store using inline confirmation (no Navigator dialog).
        await tester.tap(find.byTooltip('Clear store'));
        await tester.pumpAndSettle();
        expect(find.text('Clear all keys in this store?'), findsOneWidget);
        await tester.tap(find.text('Confirm'));
        await tester.pump();
        expect(cache.entries, isEmpty);
        expect(find.text('No storage keys found.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
      },
    );
  });
}

class _RealHttpOverrides extends HttpOverrides {}
