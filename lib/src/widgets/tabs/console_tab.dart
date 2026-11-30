import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controller/floating_devtools_controller.dart';
import '../../models/console_log.dart';

/// Console inspector tab displaying recorded [ConsoleLog] entries with
/// level filters (`All`, `Info`, `Warning`, `Error`), real-time text search,
/// expandable stack traces, and clipboard copy support.
class ConsoleTab extends StatefulWidget {
  /// Creates a [ConsoleTab].
  const ConsoleTab({super.key, required this.controller});

  /// Controller providing recorded [ConsoleLog] entries.
  final FloatingDevToolsController controller;

  @override
  State<ConsoleTab> createState() => _ConsoleTabState();
}

class _ConsoleTabState extends State<ConsoleTab> {
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<ConsoleLogLevel?> _filterLevelNotifier =
      ValueNotifier<ConsoleLogLevel?>(null);
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');
  final ValueNotifier<ConsoleLog?> _detailLogNotifier =
      ValueNotifier<ConsoleLog?>(null);
  final ValueNotifier<String?> _toastNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<Set<int>> _expandedNotifier = ValueNotifier<Set<int>>(
    <int>{},
  );
  Timer? _toastTimer;

  @override
  void dispose() {
    _searchController.dispose();
    _filterLevelNotifier.dispose();
    _queryNotifier.dispose();
    _detailLogNotifier.dispose();
    _toastNotifier.dispose();
    _expandedNotifier.dispose();
    _toastTimer?.cancel();
    super.dispose();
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

  Future<void> _copyLog(ConsoleLog log) async {
    final time = _formatCompactTime(log.timestamp);
    final buffer = StringBuffer()
      ..write('[${log.level.name.toUpperCase()}] $time ')
      ..writeln(log.message);
    if (log.stackTrace != null) {
      buffer.writeln(log.stackTrace.toString());
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString().trimRight()));
    if (mounted) {
      _showToast('Copied log to clipboard');
    }
  }

  void _toggleExpanded(int identityKey) {
    final next = Set<int>.of(_expandedNotifier.value);
    if (!next.remove(identityKey)) {
      next.add(identityKey);
    }
    _expandedNotifier.value = next;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        ValueListenableBuilder<ConsoleLog?>(
          valueListenable: _detailLogNotifier,
          builder: (context, detailLog, _) {
            if (detailLog != null) {
              return ListenableBuilder(
                listenable: widget.controller.consoleLogsListenable,
                builder: (context, _) {
                  if (!widget.controller.consoleLogs.contains(detailLog)) {
                    return _buildListContent();
                  }
                  return _ConsoleLogDetailPanel(
                    log: detailLog,
                    onBack: () => _detailLogNotifier.value = null,
                    onCopy: () => _copyLog(detailLog),
                  );
                },
              );
            }
            return _buildListContent();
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
                        Text(
                          toastMessage,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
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

  Widget _buildListContent() {
    final listListenable = Listenable.merge(<Listenable>[
      widget.controller.consoleLogsListenable,
      _filterLevelNotifier,
      _queryNotifier,
    ]);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: TextField(
            controller: _searchController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search console logs or stack trace...',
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
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 6, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: ValueListenableBuilder<ConsoleLogLevel?>(
                  valueListenable: _filterLevelNotifier,
                  builder: (context, activeLevel, _) {
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          _buildLevelFilterChip(null, 'All', activeLevel),
                          const SizedBox(width: 6),
                          _buildLevelFilterChip(
                            ConsoleLogLevel.info,
                            'Info',
                            activeLevel,
                          ),
                          const SizedBox(width: 6),
                          _buildLevelFilterChip(
                            ConsoleLogLevel.warning,
                            'Warning',
                            activeLevel,
                          ),
                          const SizedBox(width: 6),
                          _buildLevelFilterChip(
                            ConsoleLogLevel.error,
                            'Error',
                            activeLevel,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  _expandedNotifier.value = <int>{};
                  widget.controller.clearConsoleLogs();
                },
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Clear', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0xFF232834)),
        Expanded(
          child: ListenableBuilder(
            listenable: listListenable,
            builder: (context, _) {
              final activeLevel = _filterLevelNotifier.value;
              final normalizedQuery = _queryNotifier.value.trim().toLowerCase();
              final filtered = widget.controller.consoleLogs.reversed
                  .where((log) {
                    if (activeLevel != null && log.level != activeLevel) {
                      return false;
                    }
                    if (normalizedQuery.isEmpty) {
                      return true;
                    }
                    final matchesMessage = log.message.toLowerCase().contains(
                      normalizedQuery,
                    );
                    final matchesStack =
                        log.stackTrace?.toString().toLowerCase().contains(
                          normalizedQuery,
                        ) ??
                        false;
                    return matchesMessage || matchesStack;
                  })
                  .toList(growable: false);

              if (filtered.isEmpty) {
                return const Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.terminal_rounded,
                          color: Colors.white24,
                          size: 40,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'No console logs recorded.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white38, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                itemCount: filtered.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Color(0xFF232834)),
                itemBuilder: (context, index) {
                  final log = filtered[index];
                  final identityKey = identityHashCode(log);

                  return ValueListenableBuilder<Set<int>>(
                    valueListenable: _expandedNotifier,
                    builder: (context, expandedSet, _) {
                      return _ConsoleLogRow(
                        log: log,
                        isStackExpanded: expandedSet.contains(identityKey),
                        onToggleStack: () => _toggleExpanded(identityKey),
                        onOpenDetail: () => _detailLogNotifier.value = log,
                        onCopy: () => _copyLog(log),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLevelFilterChip(
    ConsoleLogLevel? level,
    String label,
    ConsoleLogLevel? activeLevel,
  ) {
    final selected = activeLevel == level;
    return GestureDetector(
      onTap: () => _filterLevelNotifier.value = level,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF64D2FF).withValues(alpha: 0.2)
              : const Color(0xFF1C2029),
          borderRadius: BorderRadius.circular(16),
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

class _ConsoleLogRow extends StatelessWidget {
  const _ConsoleLogRow({
    required this.log,
    required this.isStackExpanded,
    required this.onToggleStack,
    required this.onOpenDetail,
    required this.onCopy,
  });

  final ConsoleLog log;
  final bool isStackExpanded;
  final VoidCallback onToggleStack;
  final VoidCallback onOpenDetail;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final color = _levelColor(log.level);
    final hasStack =
        log.stackTrace != null && log.stackTrace.toString().trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: color.withValues(alpha: 0.45)),
                ),
                child: Text(
                  log.level.name.toUpperCase(),
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _formatCompactTime(log.timestamp),
                style: const TextStyle(
                  color: Colors.white54,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
              const Spacer(),
              if (hasStack)
                TextButton.icon(
                  onPressed: onToggleStack,
                  icon: Icon(
                    isStackExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 16,
                  ),
                  label: Text(
                    isStackExpanded ? 'Hide trace' : 'Stack trace',
                    style: const TextStyle(fontSize: 11),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF64D2FF),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                iconSize: 16,
                icon: const Icon(
                  Icons.open_in_full_rounded,
                  color: Colors.white54,
                ),
                tooltip: 'View full log',
                onPressed: onOpenDetail,
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                iconSize: 16,
                icon: const Icon(Icons.copy_rounded, color: Colors.white54),
                tooltip: 'Copy log',
                onPressed: onCopy,
              ),
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(
            log.message,
            style: TextStyle(
              color: log.level == ConsoleLogLevel.error
                  ? const Color(0xFFFFD6D6)
                  : Colors.white,
              fontSize: 13,
            ),
          ),
          if (hasStack && isStackExpanded) ...<Widget>[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF1C2029),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFF282E3A)),
              ),
              child: SelectableText(
                log.stackTrace.toString(),
                style: const TextStyle(
                  color: Colors.white70,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConsoleLogDetailPanel extends StatelessWidget {
  const _ConsoleLogDetailPanel({
    required this.log,
    required this.onBack,
    required this.onCopy,
  });

  final ConsoleLog log;
  final VoidCallback onBack;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final color = _levelColor(log.level);

    return Column(
      children: <Widget>[
        Container(
          color: const Color(0xFF1C2029),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                tooltip: 'Back to console',
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  log.level.name.toUpperCase(),
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _formatCompactTime(log.timestamp),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onCopy,
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy log', style: TextStyle(fontSize: 12)),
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
                'Message',
                style: TextStyle(
                  color: Color(0xFF64D2FF),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C2029),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF282E3A)),
                ),
                child: SelectableText(
                  log.message,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              if (log.stackTrace != null &&
                  log.stackTrace.toString().trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                const Text(
                  'Full Stack Trace',
                  style: TextStyle(
                    color: Color(0xFF64D2FF),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C2029),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF282E3A)),
                  ),
                  child: SelectableText(
                    log.stackTrace.toString(),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

Color _levelColor(ConsoleLogLevel level) {
  return switch (level) {
    ConsoleLogLevel.info => const Color(0xFF64D2FF),
    ConsoleLogLevel.warning => const Color(0xFFFFB74D),
    ConsoleLogLevel.error => const Color(0xFFFF6B6B),
  };
}

String _formatCompactTime(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  final s = dt.second.toString().padLeft(2, '0');
  return '$h:$m:$s';
}
