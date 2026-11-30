import 'dart:async';

import 'package:flutter/foundation.dart';

/// Interface for connecting local key-value storage (such as
/// `SharedPreferences`, `FlutterSecureStorage`, Hive boxes, or in-memory
/// caches) to the Storage Explorer tab in [FloatingDevTools].
///
/// Implement this class in ~10 lines to inspect, edit, and delete keys from
/// any persistence backend without adding external dependencies to
/// `floating_devtools`.
abstract class DevStorageAdapter {
  /// Display name shown in the Storage Explorer store selector.
  String get name;

  /// Returns all key-value pairs currently stored in this backend.
  FutureOr<Map<String, Object?>> readAll();

  /// Creates or updates [key] with [value].
  FutureOr<void> write(String key, Object? value);

  /// Removes [key] from this storage backend.
  FutureOr<void> delete(String key);

  /// Removes all keys from this storage backend.
  FutureOr<void> clear();
}

/// Built-in [DevStorageAdapter] backed by an in-memory [Map].
///
/// Useful for inspecting in-memory app caches, feature flags, demo apps, and
/// widget tests. Notifies listeners whenever entries are mutated.
class InMemoryStorageAdapter extends ChangeNotifier
    implements DevStorageAdapter {
  /// Creates an [InMemoryStorageAdapter] optionally pre-populated with
  /// [initialData].
  InMemoryStorageAdapter({
    this.name = 'App Cache',
    Map<String, Object?>? initialData,
  }) : _store = <String, Object?>{...?initialData};

  @override
  final String name;

  final Map<String, Object?> _store;

  /// Unmodifiable snapshot of the current in-memory entries.
  Map<String, Object?> get entries => Map<String, Object?>.unmodifiable(_store);

  @override
  Map<String, Object?> readAll() => Map<String, Object?>.unmodifiable(_store);

  @override
  void write(String key, Object? value) {
    _store[key] = value;
    notifyListeners();
  }

  @override
  void delete(String key) {
    if (_store.containsKey(key)) {
      _store.remove(key);
      notifyListeners();
    }
  }

  @override
  void clear() {
    if (_store.isEmpty) {
      return;
    }
    _store.clear();
    notifyListeners();
  }
}
