import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../adapters/storage_adapter.dart';
import '../../controller/floating_devtools_controller.dart';

/// Value types supported by the [StorageTab] inline editor.
enum StorageFieldType {
  /// UTF-8 text string.
  string,

  /// 64-bit integer.
  integer,

  /// Floating-point number.
  doublePrecision,

  /// Boolean flag.
  boolean,

  /// List of strings (`List<String>`).
  stringList,
}

/// In-app Storage Explorer tab for inspecting, editing, adding, and deleting
/// local key-value pairs (such as `SharedPreferences`, caches, or feature
/// flags) through [DevStorageAdapter] implementations.
class StorageTab extends StatefulWidget {
  /// Creates a [StorageTab].
  const StorageTab({
    super.key,
    required this.controller,
    this.adapters = const <DevStorageAdapter>[],
  });

  /// Controller providing [FloatingDevToolsController.redactedKeys] rules.
  final FloatingDevToolsController controller;

  /// Connected storage backends to explore.
  final List<DevStorageAdapter> adapters;

  @override
  State<StorageTab> createState() => _StorageTabState();
}

class _StorageTabState extends State<StorageTab> {
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<int> _selectedStoreIndex = ValueNotifier<int>(0);
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');
  final ValueNotifier<Map<String, Object?>> _entriesNotifier =
      ValueNotifier<Map<String, Object?>>(const <String, Object?>{});
  final ValueNotifier<bool> _loadingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> _errorNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<Set<String>> _revealedKeys = ValueNotifier<Set<String>>(
    <String>{},
  );
  final ValueNotifier<bool> _confirmClearNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<_EditingTarget?> _editingTarget =
      ValueNotifier<_EditingTarget?>(null);
  final ValueNotifier<String?> _toastNotifier = ValueNotifier<String?>(null);

  Listenable? _attachedListenable;
  Timer? _toastTimer;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _attachAndLoad();
  }

  @override
  void didUpdateWidget(covariant StorageTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.adapters != widget.adapters) {
      if (_selectedStoreIndex.value >= widget.adapters.length) {
        _selectedStoreIndex.value = 0;
      }
      _editingTarget.value = null;
      _confirmClearNotifier.value = false;
      _attachAndLoad();
    }
  }

  @override
  void dispose() {
    _detachListenable();
    _toastTimer?.cancel();
    _searchController.dispose();
    _selectedStoreIndex.dispose();
    _queryNotifier.dispose();
    _entriesNotifier.dispose();
    _loadingNotifier.dispose();
    _errorNotifier.dispose();
    _revealedKeys.dispose();
    _confirmClearNotifier.dispose();
    _editingTarget.dispose();
    _toastNotifier.dispose();
    super.dispose();
  }

  DevStorageAdapter? get _activeAdapter {
    if (widget.adapters.isEmpty) {
      return null;
    }
    final idx = _selectedStoreIndex.value.clamp(0, widget.adapters.length - 1);
    return widget.adapters[idx];
  }

  void _detachListenable() {
    _attachedListenable?.removeListener(_onAdapterNotified);
    _attachedListenable = null;
  }

  void _attachAndLoad() {
    _detachListenable();
    final adapter = _activeAdapter;
    if (adapter is Listenable) {
      _attachedListenable = adapter as Listenable;
      _attachedListenable!.addListener(_onAdapterNotified);
    }
    _loadEntries();
  }

  void _onAdapterNotified() {
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    final adapter = _activeAdapter;
    if (adapter == null) {
      _entriesNotifier.value = const <String, Object?>{};
      return;
    }

    final generation = ++_loadGeneration;
    _errorNotifier.value = null;

    final result = adapter.readAll();
    if (result is Future<Map<String, Object?>>) {
      _loadingNotifier.value = true;
      try {
        final data = await result;
        if (!mounted || generation != _loadGeneration) {
          return;
        }
        _entriesNotifier.value = Map<String, Object?>.unmodifiable(data);
      } catch (error) {
        if (!mounted || generation != _loadGeneration) {
          return;
        }
        _errorNotifier.value = error.toString();
      } finally {
        if (mounted && generation == _loadGeneration) {
          _loadingNotifier.value = false;
        }
      }
    } else {
      _entriesNotifier.value = Map<String, Object?>.unmodifiable(result);
      _loadingNotifier.value = false;
    }
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    _toastNotifier.value = message;
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        _toastNotifier.value = null;
      }
    });
  }

  bool _isSensitiveKey(String key) {
    final normalized = key.toLowerCase();
    for (final pattern in widget.controller.redactedKeys) {
      if (normalized.contains(pattern)) {
        return true;
      }
    }
    return false;
  }

  void _toggleReveal(String key) {
    final next = Set<String>.of(_revealedKeys.value);
    if (!next.remove(key)) {
      next.add(key);
    }
    _revealedKeys.value = next;
  }

  Future<void> _toggleBoolEntry(String key, bool currentValue) async {
    final adapter = _activeAdapter;
    if (adapter == null) {
      return;
    }
    await adapter.write(key, !currentValue);
    await _loadEntries();
    if (mounted) {
      _showToast('$key = ${!currentValue}');
    }
  }

  Future<void> _deleteEntry(String key) async {
    final adapter = _activeAdapter;
    if (adapter == null) {
      return;
    }
    await adapter.delete(key);
    if (_editingTarget.value?.originalKey == key) {
      _editingTarget.value = null;
    }
    await _loadEntries();
    if (mounted) {
      _showToast('Deleted "$key"');
    }
  }

  Future<void> _clearStore() async {
    final adapter = _activeAdapter;
    if (adapter == null) {
      return;
    }
    await adapter.clear();
    _confirmClearNotifier.value = false;
    await _loadEntries();
    if (mounted) {
      _showToast('Cleared ${adapter.name}');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.adapters.isEmpty) {
      return _buildNoAdaptersGuide();
    }

    return Stack(
      children: <Widget>[
        ValueListenableBuilder<_EditingTarget?>(
          valueListenable: _editingTarget,
          builder: (context, target, _) {
            if (target != null) {
              return _StorageEntryEditor(
                adapterName: _activeAdapter?.name ?? 'Storage',
                target: target,
                onCancel: () => _editingTarget.value = null,
                onSave: (key, value) async {
                  final adapter = _activeAdapter;
                  if (adapter == null) {
                    return;
                  }
                  await adapter.write(key, value);
                  _editingTarget.value = null;
                  await _loadEntries();
                  if (mounted) {
                    _showToast('Saved "$key"');
                  }
                },
                onDelete: target.isNew
                    ? null
                    : () => _deleteEntry(target.originalKey!),
              );
            }
            return _buildExplorerContent();
          },
        ),
        ValueListenableBuilder<String?>(
          valueListenable: _toastNotifier,
          builder: (context, toastMessage, _) {
            if (toastMessage == null) {
              return const SizedBox.shrink();
            }
            return Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF283040),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFF64D2FF).withValues(alpha: 0.6),
                      ),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF4CAF50),
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            toastMessage,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildNoAdaptersGuide() {
    return const Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.storage_rounded, color: Colors.white24, size: 42),
            SizedBox(height: 10),
            Text(
              'No storage adapters connected',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Pass DevStorageAdapter instances (such as InMemoryStorageAdapter '
              'or a SharedPreferences wrapper) to FloatingDevTools.storageAdapters '
              'to inspect, edit, and delete local keys.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExplorerContent() {
    final listListenable = Listenable.merge(<Listenable>[
      _entriesNotifier,
      _queryNotifier,
      _revealedKeys,
      _loadingNotifier,
      _errorNotifier,
    ]);

    return Column(
      children: <Widget>[
        if (widget.adapters.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: ValueListenableBuilder<int>(
              valueListenable: _selectedStoreIndex,
              builder: (context, selectedIndex, _) {
                return SizedBox(
                  height: 32,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.adapters.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final selected = index == selectedIndex;
                      return GestureDetector(
                        onTap: () {
                          if (_selectedStoreIndex.value != index) {
                            _selectedStoreIndex.value = index;
                            _confirmClearNotifier.value = false;
                            _attachAndLoad();
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF64D2FF).withValues(alpha: 0.2)
                                : const Color(0xFF1C2029),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF64D2FF)
                                  : const Color(0xFF2E3544),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            widget.adapters[index].name,
                            style: TextStyle(
                              color: selected
                                  ? const Color(0xFF64D2FF)
                                  : Colors.white70,
                              fontSize: 12,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _searchController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search key or value...',
                    hintStyle: const TextStyle(color: Colors.white38),
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 18,
                      color: Colors.white54,
                    ),
                    suffixIcon: ValueListenableBuilder<String>(
                      valueListenable: _queryNotifier,
                      builder: (context, query, _) {
                        if (query.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            size: 16,
                            color: Colors.white54,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            _queryNotifier.value = '';
                          },
                        );
                      },
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFF1C2029),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (value) => _queryNotifier.value = value,
                ),
              ),
              IconButton(
                onPressed: _loadEntries,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                tooltip: 'Refresh storage',
              ),
              IconButton(
                onPressed: () {
                  _editingTarget.value = const _EditingTarget.create();
                },
                icon: const Icon(
                  Icons.add_circle_outline_rounded,
                  color: Color(0xFF64D2FF),
                ),
                tooltip: 'Add key',
              ),
              IconButton(
                onPressed: () {
                  if (_entriesNotifier.value.isNotEmpty) {
                    _confirmClearNotifier.value = !_confirmClearNotifier.value;
                  }
                },
                icon: const Icon(
                  Icons.delete_sweep_outlined,
                  color: Colors.white70,
                ),
                tooltip: 'Clear store',
              ),
            ],
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: _confirmClearNotifier,
          builder: (context, confirming, _) {
            if (!confirming) {
              return const SizedBox.shrink();
            }
            return Container(
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF331D20),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFFF6B6B).withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'Clear all keys in this store?',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _confirmClearNotifier.value = false,
                    child: const Text(
                      'Cancel',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: _clearStore,
                    child: const Text(
                      'Confirm',
                      style: TextStyle(
                        color: Color(0xFFFF6B6B),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const Divider(height: 1, color: Color(0xFF232834)),
        Expanded(
          child: ListenableBuilder(
            listenable: listListenable,
            builder: (context, _) {
              if (_loadingNotifier.value && _entriesNotifier.value.isEmpty) {
                return const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                );
              }
              if (_errorNotifier.value != null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Failed to read storage: ${_errorNotifier.value}',
                      style: const TextStyle(
                        color: Color(0xFFFF6B6B),
                        fontSize: 12,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }

              final entries = _entriesNotifier.value;
              final query = _queryNotifier.value.trim().toLowerCase();
              final revealed = _revealedKeys.value;

              final keys = entries.keys.where((key) {
                if (query.isEmpty) {
                  return true;
                }
                if (key.toLowerCase().contains(query)) {
                  return true;
                }
                if (_isSensitiveKey(key) && !revealed.contains(key)) {
                  return false;
                }
                final valueStr = entries[key]?.toString().toLowerCase() ?? '';
                return valueStr.contains(query);
              }).toList()..sort();

              if (keys.isEmpty) {
                return const Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.storage_rounded,
                          color: Colors.white24,
                          size: 40,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'No storage keys found.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white38, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                itemCount: keys.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Color(0xFF232834)),
                itemBuilder: (context, index) {
                  final key = keys[index];
                  final value = entries[key];
                  final sensitive = _isSensitiveKey(key);
                  final isRevealed = revealed.contains(key);

                  return _StorageEntryRow(
                    entryKey: key,
                    value: value,
                    isSensitive: sensitive,
                    isRevealed: isRevealed,
                    onToggleReveal: sensitive ? () => _toggleReveal(key) : null,
                    onToggleBool: value is bool
                        ? () => _toggleBoolEntry(key, value)
                        : null,
                    onEdit: () {
                      _editingTarget.value = _EditingTarget.edit(
                        key: key,
                        value: value,
                      );
                    },
                    onDelete: () => _deleteEntry(key),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _StorageEntryRow extends StatelessWidget {
  const _StorageEntryRow({
    required this.entryKey,
    required this.value,
    required this.isSensitive,
    required this.isRevealed,
    required this.onEdit,
    required this.onDelete,
    this.onToggleReveal,
    this.onToggleBool,
  });

  final String entryKey;
  final Object? value;
  final bool isSensitive;
  final bool isRevealed;
  final VoidCallback? onToggleReveal;
  final VoidCallback? onToggleBool;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final typeLabel = _typeBadgeLabel(value);
    final typeColor = _typeBadgeColor(value);
    final masked = isSensitive && !isRevealed;
    final preview = masked ? '***' : _formatPreview(value);

    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 44,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: typeColor.withValues(alpha: 0.45)),
              ),
              alignment: Alignment.center,
              child: Text(
                typeLabel,
                style: TextStyle(
                  color: typeColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    entryKey,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: masked ? Colors.amberAccent : Colors.white70,
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (onToggleReveal != null)
              IconButton(
                icon: Icon(
                  isRevealed
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: Colors.white54,
                ),
                tooltip: isRevealed ? 'Hide value' : 'Reveal value',
                onPressed: onToggleReveal,
              ),
            if (onToggleBool != null)
              Switch.adaptive(
                value: value! as bool,
                activeTrackColor: const Color(0xFF64D2FF),
                onChanged: (_) => onToggleBool!(),
              ),
            IconButton(
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 18,
                color: Colors.white54,
              ),
              tooltip: 'Delete key',
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }

  String _typeBadgeLabel(Object? val) {
    if (val == null) return 'NULL';
    if (val is bool) return 'BOOL';
    if (val is int) return 'INT';
    if (val is double) return 'DBL';
    if (val is List) return 'LIST';
    if (val is Map) return 'MAP';
    return 'STR';
  }

  Color _typeBadgeColor(Object? val) {
    if (val == null) return Colors.white38;
    if (val is bool) return const Color(0xFFCE93D8);
    if (val is num) return const Color(0xFFFFB74D);
    if (val is List || val is Map) return const Color(0xFF81C784);
    return const Color(0xFF64D2FF);
  }

  String _formatPreview(Object? val) {
    if (val == null) return 'null';
    if (val is List || val is Map) {
      try {
        return jsonEncode(val);
      } on Object {
        return val.toString();
      }
    }
    return val.toString();
  }
}

class _EditingTarget {
  const _EditingTarget.create()
    : isNew = true,
      originalKey = null,
      initialValue = '';

  const _EditingTarget.edit({required String key, required Object? value})
    : isNew = false,
      originalKey = key,
      initialValue = value;

  final bool isNew;
  final String? originalKey;
  final Object? initialValue;
}

class _StorageEntryEditor extends StatefulWidget {
  const _StorageEntryEditor({
    required this.adapterName,
    required this.target,
    required this.onCancel,
    required this.onSave,
    this.onDelete,
  });

  final String adapterName;
  final _EditingTarget target;
  final VoidCallback onCancel;
  final Future<void> Function(String key, Object? value) onSave;
  final Future<void> Function()? onDelete;

  @override
  State<_StorageEntryEditor> createState() => _StorageEntryEditorState();
}

class _StorageEntryEditorState extends State<_StorageEntryEditor> {
  late final TextEditingController _keyController;
  late final TextEditingController _valueController;
  late final ValueNotifier<StorageFieldType> _typeNotifier;
  late final ValueNotifier<bool> _boolNotifier;
  final ValueNotifier<String?> _validationError = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(
      text: widget.target.originalKey ?? '',
    );
    final initialType = _inferType(widget.target.initialValue);
    _typeNotifier = ValueNotifier<StorageFieldType>(initialType);
    _boolNotifier = ValueNotifier<bool>(
      widget.target.initialValue is bool
          ? widget.target.initialValue! as bool
          : false,
    );
    _valueController = TextEditingController(
      text: _serializeInitialValue(widget.target.initialValue, initialType),
    );
  }

  @override
  void dispose() {
    _keyController.dispose();
    _valueController.dispose();
    _typeNotifier.dispose();
    _boolNotifier.dispose();
    _validationError.dispose();
    super.dispose();
  }

  StorageFieldType _inferType(Object? value) {
    if (value is bool) return StorageFieldType.boolean;
    if (value is int) return StorageFieldType.integer;
    if (value is double) return StorageFieldType.doublePrecision;
    if (value is List) return StorageFieldType.stringList;
    return StorageFieldType.string;
  }

  String _serializeInitialValue(Object? value, StorageFieldType type) {
    if (value == null) return '';
    if (type == StorageFieldType.stringList && value is List) {
      return value.map((e) => e.toString()).join('\n');
    }
    return value.toString();
  }

  Future<void> _submit() async {
    final key = _keyController.text.trim();
    if (key.isEmpty) {
      _validationError.value = 'Key cannot be empty.';
      return;
    }

    final type = _typeNotifier.value;
    Object? parsedValue;

    switch (type) {
      case StorageFieldType.string:
        parsedValue = _valueController.text;
      case StorageFieldType.integer:
        final parsed = int.tryParse(_valueController.text.trim());
        if (parsed == null) {
          _validationError.value = 'Enter a valid integer value.';
          return;
        }
        parsedValue = parsed;
      case StorageFieldType.doublePrecision:
        final parsed = double.tryParse(_valueController.text.trim());
        if (parsed == null) {
          _validationError.value = 'Enter a valid decimal number.';
          return;
        }
        parsedValue = parsed;
      case StorageFieldType.boolean:
        parsedValue = _boolNotifier.value;
      case StorageFieldType.stringList:
        final raw = _valueController.text.trim();
        if (raw.isEmpty) {
          parsedValue = <String>[];
        } else if (raw.startsWith('[')) {
          try {
            final decoded = jsonDecode(raw);
            if (decoded is List) {
              parsedValue = decoded
                  .map((e) => e.toString())
                  .toList(growable: false);
            } else {
              _validationError.value = 'JSON list expected.';
              return;
            }
          } on FormatException {
            _validationError.value = 'Invalid JSON array syntax.';
            return;
          }
        } else {
          parsedValue = raw
              .split(RegExp(r'[\n,]'))
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(growable: false);
        }
    }

    _validationError.value = null;
    await widget.onSave(key, parsedValue);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Container(
          color: const Color(0xFF1C2029),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: widget.onCancel,
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                tooltip: 'Back to storage',
              ),
              Expanded(
                child: Text(
                  widget.target.isNew
                      ? 'Add Key • ${widget.adapterName}'
                      : 'Edit Key • ${widget.adapterName}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
              if (widget.onDelete != null)
                IconButton(
                  onPressed: widget.onDelete,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFFFF6B6B),
                  ),
                  tooltip: 'Delete key',
                ),
              TextButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.save_rounded, size: 16),
                label: const Text('Save', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF64D2FF),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: <Widget>[
              const Text(
                'Key',
                style: TextStyle(
                  color: Color(0xFF64D2FF),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _keyController,
                readOnly: !widget.target.isNew,
                style: TextStyle(
                  color: widget.target.isNew ? Colors.white : Colors.white70,
                  fontFamily: 'monospace',
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: 'e.g. has_seen_onboarding',
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: const Color(0xFF1C2029),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Type',
                style: TextStyle(
                  color: Color(0xFF64D2FF),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              ValueListenableBuilder<StorageFieldType>(
                valueListenable: _typeNotifier,
                builder: (context, activeType, _) {
                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      _buildTypePill(
                        StorageFieldType.string,
                        'String',
                        activeType,
                      ),
                      _buildTypePill(
                        StorageFieldType.integer,
                        'int',
                        activeType,
                      ),
                      _buildTypePill(
                        StorageFieldType.doublePrecision,
                        'double',
                        activeType,
                      ),
                      _buildTypePill(
                        StorageFieldType.boolean,
                        'bool',
                        activeType,
                      ),
                      _buildTypePill(
                        StorageFieldType.stringList,
                        'List<String>',
                        activeType,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              const Text(
                'Value',
                style: TextStyle(
                  color: Color(0xFF64D2FF),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              ValueListenableBuilder<StorageFieldType>(
                valueListenable: _typeNotifier,
                builder: (context, type, _) {
                  if (type == StorageFieldType.boolean) {
                    return ValueListenableBuilder<bool>(
                      valueListenable: _boolNotifier,
                      builder: (context, val, _) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C2029),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: <Widget>[
                              Text(
                                val ? 'true' : 'false',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                ),
                              ),
                              const Spacer(),
                              Switch.adaptive(
                                value: val,
                                activeTrackColor: const Color(0xFF64D2FF),
                                onChanged: (next) => _boolNotifier.value = next,
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  }

                  return TextField(
                    controller: _valueController,
                    maxLines:
                        type == StorageFieldType.integer ||
                            type == StorageFieldType.doublePrecision
                        ? 1
                        : 5,
                    keyboardType:
                        type == StorageFieldType.integer ||
                            type == StorageFieldType.doublePrecision
                        ? const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          )
                        : TextInputType.multiline,
                    style: const TextStyle(
                      color: Colors.white,
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      hintText: type == StorageFieldType.stringList
                          ? 'One item per line, comma-separated, or ["a", "b"]'
                          : 'Enter value...',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: const Color(0xFF1C2029),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  );
                },
              ),
              ValueListenableBuilder<String?>(
                valueListenable: _validationError,
                builder: (context, error, _) {
                  if (error == null) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error,
                      style: const TextStyle(
                        color: Color(0xFFFF6B6B),
                        fontSize: 12,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTypePill(
    StorageFieldType type,
    String label,
    StorageFieldType activeType,
  ) {
    final selected = activeType == type;
    return GestureDetector(
      onTap: () {
        _validationError.value = null;
        _typeNotifier.value = type;
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF64D2FF).withValues(alpha: 0.2)
              : const Color(0xFF1C2029),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF64D2FF) : const Color(0xFF2E3544),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF64D2FF) : Colors.white70,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
