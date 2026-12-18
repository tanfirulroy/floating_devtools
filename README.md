# floating_devtools

An in-app floating developer inspector for Flutter with **zero external dependencies**. Inspect HTTP traffic, console logs, uncaught `FlutterError` exceptions, device metrics, and custom developer tools directly inside your app.

## Screenshots

| Floating Bubble | Network Inspector | JSON Detail & cURL |
| :---: | :---: | :---: |
| ![Floating Bubble](https://raw.githubusercontent.com/tanfirulroy/floating_devtools/main/doc/screenshots/01_floating_bubble.png) | ![Network Inspector](https://raw.githubusercontent.com/tanfirulroy/floating_devtools/main/doc/screenshots/02_network_inspector.png) | ![JSON Detail](https://raw.githubusercontent.com/tanfirulroy/floating_devtools/main/doc/screenshots/03_network_json_detail.png) |

| Console & Errors | Storage Explorer | Tools & Device Info |
| :---: | :---: | :---: |
| ![Console Inspector](https://raw.githubusercontent.com/tanfirulroy/floating_devtools/main/doc/screenshots/04_console_inspector.png) | ![Storage Explorer](https://raw.githubusercontent.com/tanfirulroy/floating_devtools/main/doc/screenshots/05_storage_explorer.png) | ![Tools Tab](https://raw.githubusercontent.com/tanfirulroy/floating_devtools/main/doc/screenshots/06_tools_tab.png) |

## Features

- **Zero External Dependencies**: Built purely with the Flutter SDK (`flutter/material.dart`, `flutter/foundation.dart`, `dart:convert`, `dart:collection`, and conditional `dart:io`).
- **Safe Ring-Buffer Memory Management**: `FloatingDevToolsController` bounds stored logs in memory (default `100` network logs, `200` console logs) to prevent memory leaks during long sessions.
- **Automatic Sensitive Data Redaction**: Case-insensitively masks sensitive keys (`authorization`, `cookie`, `password`, `token`, `secret` by default) to `***` across headers, nested maps, and JSON payloads.
- **Draggable Snap-to-Edge Bubble**: Freely draggable across the screen, respects `SafeArea`, snaps to the left or right edge on release, and shows a red unread badge when HTTP `>= 400` or error logs occur.
- **Network Inspector**:
  - Real-time search by URL or HTTP method, plus `All`, `2xx`, and `4xx/5xx` filter chips.
  - Detail view with `Overview`, `Request`, and `Response` sub-tabs.
  - Pure-Flutter `JsonTreeViewer` with expand/collapse and plain-text fallback for non-JSON responses.
  - One-tap **Copy as cURL** (masked by default, with optional unmasked export).
- **Console & Error Inspector**:
  - Level filters (`All`, `Info`, `Warning`, `Error`), real-time text search, compact `HH:mm:ss` timestamps, expandable/full-view `stackTrace` reader, and clipboard copy.
  - `captureFlutterErrors()` wraps `FlutterError.onError` without overwriting any existing handler (such as Crashlytics or Sentry).
- **Tools & Device Info + Custom Extensions**:
  - Live **Device & Screen Info** (`width x height`, `devicePixelRatio`, `textScaler`, active platform, and `Light`/`Dark` theme mode).
  - Register custom quick actions (`DevAction`) and custom tabs (`DevCustomTab`).
- **HTTP Client Adapters**:
  - `DevToolsNetworkLogger` for `Dio`, `package:http`, or any custom client.
  - `DevToolsHttpClientWrapper` & `DevToolsHttpOverrides` for `dart:io` `HttpClient`.

## Installation

Add `floating_devtools` to your `pubspec.yaml`:

```yaml
dependencies:
  floating_devtools: ^0.0.3
```

Then run:

```bash
flutter pub get
```

## Minimal Usage (`MaterialApp.builder`)

Wrap your app inside `MaterialApp.builder` and guard `enabled` with `!kReleaseMode`:

```dart
import 'package:floating_devtools/floating_devtools.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

void main() {
  final devToolsController = FloatingDevToolsController()
    ..captureFlutterErrors();

  runApp(MyApp(devToolsController: devToolsController));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.devToolsController});

  final FloatingDevToolsController devToolsController;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      builder: (context, child) {
        return FloatingDevTools(
          controller: devToolsController,
          enabled: !kReleaseMode,
          child: child,
        );
      },
      home: const Scaffold(
        body: Center(child: Text('Hello World')),
      ),
    );
  }
}
```

## HTTP Integration

Because `floating_devtools` carries zero third-party dependencies, you can integrate `Dio`, `package:http`, or `dart:io` `HttpClient` in just a few lines.

### 1. `Dio` Interceptor (via `DevToolsNetworkLogger`)

```dart
final logger = DevToolsNetworkLogger(devToolsController);

dio.interceptors.add(
  InterceptorsWrapper(
    onRequest: (options, handler) {
      options.extra['_dtId'] = logger.onRequest(
        method: options.method,
        uri: options.uri,
        headers: options.headers,
        body: options.data,
      );
      handler.next(options);
    },
    onResponse: (response, handler) {
      logger.onResponse(
        id: response.requestOptions.extra['_dtId'] as String?,
        statusCode: response.statusCode,
        headers: response.headers.map,
        body: response.data,
      );
      handler.next(response);
    },
    onError: (error, handler) {
      logger.onError(
        id: error.requestOptions.extra['_dtId'] as String?,
        statusCode: error.response?.statusCode,
        headers: error.response?.headers.map,
        body: error.response?.data,
        error: error.message ?? error,
      );
      handler.next(error);
    },
  ),
);
```

### 2. `package:http` (via `DevToolsNetworkLogger.trace` or `IOClient`)

Option A — Wrap individual calls with `trace`:

```dart
final logger = DevToolsNetworkLogger(devToolsController);

final response = await logger.trace(
  method: 'GET',
  uri: Uri.parse('https://api.example.com/users'),
  execute: () => http.get(Uri.parse('https://api.example.com/users')),
  statusCodeExtractor: (res) => res.statusCode,
  responseHeadersExtractor: (res) => res.headers,
  responseBodyExtractor: (res) => res.body,
);
```

Option B — Wrap `IOClient` from `package:http/io_client.dart` (mobile/desktop):

```dart
final client = IOClient(DevToolsHttpClientWrapper(devToolsController));
```

### 3. Global `dart:io` `HttpClient`

Enable global capture in debug builds with one line:

```dart
if (!kReleaseMode) {
  HttpOverrides.global = DevToolsHttpOverrides(devToolsController);
}
```

## Quick Actions & Custom Tabs

Add quick actions to the **Tools** tab or append your own inspector tabs:

```dart
FloatingDevTools(
  controller: devToolsController,
  enabled: !kReleaseMode,
  actions: [
    DevAction(
      label: 'Switch API Environment',
      description: 'Toggle between dev and staging endpoints',
      icon: Icons.swap_horiz_rounded,
      onPressed: () {
        // Update app environment state
      },
    ),
  ],
  customTabs: [
    DevCustomTab(
      title: 'Env',
      icon: Icons.dns_rounded,
      builder: (context) => const Center(child: Text('Staging')),
    ),
  ],
  child: child,
)
```

## Storage Explorer

Inspect, edit, add, and delete local key-value pairs (such as `SharedPreferences`, in-memory caches, or feature flags) without reinstalling your app.

Implement `DevStorageAdapter` for any persistence package (for example `SharedPreferences`):

```dart
class SharedPrefsStorageAdapter implements DevStorageAdapter {
  SharedPrefsStorageAdapter(this._prefs);
  final SharedPreferences _prefs;

  @override
  String get name => 'SharedPreferences';

  @override
  Map<String, Object?> readAll() => {
        for (final key in _prefs.getKeys()) key: _prefs.get(key),
      };

  @override
  Future<void> write(String key, Object? value) async {
    if (value is bool) await _prefs.setBool(key, value);
    if (value is int) await _prefs.setInt(key, value);
    if (value is double) await _prefs.setDouble(key, value);
    if (value is String) await _prefs.setString(key, value);
    if (value is List<String>) await _prefs.setStringList(key, value);
  }

  @override
  Future<void> delete(String key) => _prefs.remove(key);

  @override
  Future<void> clear() => _prefs.clear();
}
```

Pass one or more adapters (including the built-in `InMemoryStorageAdapter`) to `FloatingDevTools`:

```dart
FloatingDevTools(
  controller: devToolsController,
  enabled: !kReleaseMode,
  storageAdapters: [
    SharedPrefsStorageAdapter(prefs),
    InMemoryStorageAdapter(name: 'Session Cache', initialData: {'step': 2}),
  ],
  child: child,
)
```

Sensitive keys matching `controller.redactedKeys` are automatically masked (`***`) in the Storage Explorer until explicitly revealed.

## Security & Release Mode Guidelines

1. **Always disable in release builds:**
   Pass `enabled: !kReleaseMode` (or `kDebugMode`) to `FloatingDevTools`. When `enabled` is `false`, `FloatingDevTools.build` immediately returns `child` untouched without creating a `Stack`, `Overlay`, `DraggableBubble`, or attaching any listener to the controller.
2. **Guard error & HTTP hooks in release builds:**
   Only call `controller.captureFlutterErrors()` and `HttpOverrides.global = ...` when `!kReleaseMode` so production builds do not buffer network/console telemetry in memory.
3. **Customize `redactedKeys`:**
   By default, `FloatingDevToolsController` redacts any key containing `authorization`, `cookie`, `password`, `token`, or `secret` (case-insensitive). You can extend or override `redactedKeys`:
   ```dart
   final controller = FloatingDevToolsController(
     redactedKeys: ['authorization', 'cookie', 'password', 'token', 'secret', 'x-api-key'],
     retainUnmaskedLogs: false, // Never retain raw secrets even for unmasked cURL export
   );
   ```
   Setting `retainUnmaskedLogs: false` guarantees that raw sensitive values are discarded immediately at log ingestion time and never stored in memory.

## Example App

See [example/lib/main.dart](example/lib/main.dart) for a complete runnable demo featuring simulated `200 OK`, `401 Unauthorized` (with `Bearer` token redaction), `500 Internal Server Error`, console logs, simulated `FlutterError`, and live environment switching via `DevAction`.
