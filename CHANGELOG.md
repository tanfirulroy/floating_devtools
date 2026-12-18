## 0.0.3

* Fixed `README.md` screenshot image URLs to use absolute `raw.githubusercontent.com` links so images render properly on pub.dev.

## 0.0.2

* Added package screenshots to `pubspec.yaml` and `README.md` showcasing the floating bubble, Network Inspector, JSON detail view, Console Inspector, Storage Explorer, and Tools tab.

## 0.0.1

* Initial release of `floating_devtools`:
  * Draggable snap-to-edge floating bubble with unread error badge.
  * Network Inspector with search, status filters, JSON tree viewer, and cURL export.
  * Console & Error Inspector with `FlutterError.onError` capture and stack trace viewer.
  * Storage Explorer via `DevStorageAdapter` and built-in `InMemoryStorageAdapter`.
  * Tools tab with live device/screen info, custom `DevAction` buttons, and `DevCustomTab` support.
  * Automatic case-insensitive redaction for sensitive headers, payloads, and storage keys.
  * Zero external dependencies (`Dio`, `package:http`, and `dart:io` `HttpClient` adapters included).
