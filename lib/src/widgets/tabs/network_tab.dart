import 'package:flutter/material.dart';

import '../../controller/floating_devtools_controller.dart';
import '../../models/network_log.dart';
import 'network_detail_view.dart';

/// Quick status filter options for [NetworkTab].
enum NetworkStatusFilter {
  /// Show all recorded requests.
  all,

  /// Show only successful 2xx responses.
  success2xx,

  /// Show only 4xx/5xx responses or failed requests.
  error4xx5xx,
}

/// Network inspector tab displaying searchable, filterable HTTP request logs
/// and navigating into [NetworkDetailView] when an entry is selected.
class NetworkTab extends StatefulWidget {
  /// Creates a [NetworkTab].
  const NetworkTab({super.key, required this.controller});

  /// Controller providing recorded [NetworkLog] entries.
  final FloatingDevToolsController controller;

  @override
  State<NetworkTab> createState() => _NetworkTabState();
}

class _NetworkTabState extends State<NetworkTab> {
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');
  final ValueNotifier<NetworkStatusFilter> _statusFilterNotifier =
      ValueNotifier<NetworkStatusFilter>(NetworkStatusFilter.all);
  final ValueNotifier<String?> _selectedLogIdNotifier = ValueNotifier<String?>(
    null,
  );

  @override
  void dispose() {
    _searchController.dispose();
    _queryNotifier.dispose();
    _statusFilterNotifier.dispose();
    _selectedLogIdNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: _selectedLogIdNotifier,
      builder: (context, selectedId, _) {
        if (selectedId != null) {
          return ListenableBuilder(
            listenable: widget.controller.networkLogsListenable,
            builder: (context, _) {
              final selected = widget.controller.getNetworkLogById(selectedId);
              if (selected == null) {
                return _buildListView();
              }
              return NetworkDetailView(
                controller: widget.controller,
                log: selected,
                onBack: () => _selectedLogIdNotifier.value = null,
              );
            },
          );
        }
        return _buildListView();
      },
    );
  }

  Widget _buildListView() {
    final listListenable = Listenable.merge(<Listenable>[
      widget.controller.networkLogsListenable,
      _queryNotifier,
      _statusFilterNotifier,
    ]);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: TextField(
            controller: _searchController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search by URL or method...',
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
                child: ValueListenableBuilder<NetworkStatusFilter>(
                  valueListenable: _statusFilterNotifier,
                  builder: (context, activeFilter, _) {
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          _buildFilterChip(
                            NetworkStatusFilter.all,
                            'All',
                            activeFilter,
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            NetworkStatusFilter.success2xx,
                            '2xx',
                            activeFilter,
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            NetworkStatusFilter.error4xx5xx,
                            '4xx/5xx',
                            activeFilter,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              TextButton.icon(
                onPressed: widget.controller.clearNetworkLogs,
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
              final normalizedQuery = _queryNotifier.value.trim().toLowerCase();
              final activeFilter = _statusFilterNotifier.value;
              final filtered = widget.controller.networkLogs.reversed
                  .where((log) {
                    if (!_matchesStatusFilter(log, activeFilter)) {
                      return false;
                    }
                    if (normalizedQuery.isEmpty) {
                      return true;
                    }
                    return log.url.toLowerCase().contains(normalizedQuery) ||
                        log.method.toLowerCase().contains(normalizedQuery);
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
                          Icons.swap_vert_rounded,
                          color: Colors.white24,
                          size: 40,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'No network requests recorded.',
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
                  return _NetworkLogRow(
                    log: log,
                    onTap: () => _selectedLogIdNotifier.value = log.id,
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  bool _matchesStatusFilter(NetworkLog log, NetworkStatusFilter activeFilter) {
    final code = log.statusCode;
    return switch (activeFilter) {
      NetworkStatusFilter.all => true,
      NetworkStatusFilter.success2xx =>
        code != null && code >= 200 && code < 300,
      NetworkStatusFilter.error4xx5xx =>
        (code != null && code >= 400) ||
            (log.errorMessage != null && log.errorMessage!.isNotEmpty),
    };
  }

  Widget _buildFilterChip(
    NetworkStatusFilter filter,
    String label,
    NetworkStatusFilter activeFilter,
  ) {
    final selected = activeFilter == filter;
    return GestureDetector(
      onTap: () => _statusFilterNotifier.value = filter,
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

class _NetworkLogRow extends StatelessWidget {
  const _NetworkLogRow({required this.log, required this.onTap});

  final NetworkLog log;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final method = log.method.toUpperCase();
    final methodColor = _methodColor(method);
    final statusColor = _statusColor(log);
    final statusText =
        log.statusCode?.toString() ??
        (log.errorMessage != null && log.errorMessage!.isNotEmpty
            ? 'ERR'
            : '...');

    final uri = Uri.tryParse(log.url);
    final pathDisplay = _extractPath(uri, log.url);
    final hostDisplay = uri != null && uri.host.isNotEmpty ? uri.host : null;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            SizedBox(
              width: 58,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: methodColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      method,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: methodColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.55),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      statusText,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    pathDisplay,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    <String>[
                      ?hostDisplay,
                      _formatTime(log.startTime),
                      if (log.durationMs != null) '${log.durationMs} ms',
                    ].join('  •  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          ],
        ),
      ),
    );
  }

  String _extractPath(Uri? uri, String rawUrl) {
    if (uri == null || !uri.hasScheme) {
      return rawUrl;
    }
    final path = uri.path.isEmpty ? '/' : uri.path;
    return uri.hasQuery ? '$path?${uri.query}' : path;
  }

  Color _methodColor(String method) {
    return switch (method) {
      'GET' => const Color(0xFF64D2FF),
      'POST' => const Color(0xFF81C784),
      'PUT' || 'PATCH' => const Color(0xFFFFB74D),
      'DELETE' => const Color(0xFFFF6B6B),
      _ => Colors.white70,
    };
  }

  Color _statusColor(NetworkLog log) {
    final code = log.statusCode;
    if ((code != null && code >= 400) ||
        (log.errorMessage != null && log.errorMessage!.isNotEmpty)) {
      return const Color(0xFFFF6B6B);
    }
    if (code == null) {
      return const Color(0xFFFFB74D);
    }
    if (code >= 200 && code < 300) {
      return const Color(0xFF4CAF50);
    }
    if (code >= 300 && code < 400) {
      return const Color(0xFFFF9800);
    }
    return const Color(0xFF64D2FF);
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    final ms = dt.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }
}
