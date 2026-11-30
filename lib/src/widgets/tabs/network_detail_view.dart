import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controller/floating_devtools_controller.dart';
import '../../models/network_log.dart';

/// Detailed view for a single [NetworkLog] entry with `Overview`, `Request`,
/// and `Response` sub-tabs, an interactive [JsonTreeViewer], and cURL export.
class NetworkDetailView extends StatefulWidget {
  /// Creates a [NetworkDetailView].
  const NetworkDetailView({
    super.key,
    required this.controller,
    required this.log,
    required this.onBack,
  });

  /// Controller providing redaction rules and optional unmasked log lookup.
  final FloatingDevToolsController controller;

  /// Network log entry to inspect.
  final NetworkLog log;

  /// Callback invoked when the user returns to the request list.
  final VoidCallback onBack;

  /// Builds a POSIX-safe `curl` command string for [log].
  ///
  /// Sensitive keys remain masked when [log] has already been redacted by
  /// [FloatingDevToolsController.redactNetworkLog].
  static String buildCurlCommand(NetworkLog log) {
    final buffer = StringBuffer()
      ..write('curl -X ${log.method.toUpperCase()} ')
      ..write(_shellQuote(log.url));

    final headers = log.requestHeaders;
    if (headers != null && headers.isNotEmpty) {
      headers.forEach((key, value) {
        buffer.write(' \\\n  -H ${_shellQuote('$key: $value')}');
      });
    }

    final body = log.requestBody;
    if (body != null) {
      String? serialized;
      if (body is String) {
        if (body.isNotEmpty) {
          serialized = body;
        }
      } else if (body is Map || body is List) {
        serialized = jsonEncode(body);
      } else {
        serialized = body.toString();
      }

      if (serialized != null && serialized.isNotEmpty) {
        buffer.write(' \\\n  -d ${_shellQuote(serialized)}');
      }
    }

    return buffer.toString();
  }

  static String _shellQuote(String value) {
    final escaped = value.replaceAll("'", r"'\''");
    return "'$escaped'";
  }

  @override
  State<NetworkDetailView> createState() => _NetworkDetailViewState();
}

class _NetworkDetailViewState extends State<NetworkDetailView> {
  final ValueNotifier<String?> _toastNotifier = ValueNotifier<String?>(null);
  final OverlayPortalController _curlMenuController = OverlayPortalController();
  final LayerLink _curlMenuLink = LayerLink();
  Timer? _toastTimer;

  @override
  void dispose() {
    _toastTimer?.cancel();
    _toastNotifier.dispose();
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

  Future<void> _copyCurl({required bool unmasked}) async {
    final raw = unmasked
        ? widget.controller.getUnmaskedNetworkLog(widget.log.id)
        : null;
    final targetLog = unmasked && raw != null
        ? raw
        : widget.controller.redactNetworkLog(widget.log);

    final curl = NetworkDetailView.buildCurlCommand(targetLog);
    await Clipboard.setData(ClipboardData(text: curl));

    if (!mounted) {
      return;
    }
    _showToast(
      unmasked && raw != null
          ? 'Copied unmasked cURL to clipboard'
          : 'Copied masked cURL to clipboard',
    );
  }

  @override
  Widget build(BuildContext context) {
    final storedLog = widget.controller.getNetworkLogById(widget.log.id);
    final redactedLog = identical(storedLog, widget.log)
        ? widget.log
        : widget.controller.redactNetworkLog(widget.log);
    final hasUnmasked =
        widget.controller.getUnmaskedNetworkLog(widget.log.id) != null;

    return Stack(
      children: <Widget>[
        DefaultTabController(
          length: 3,
          child: Column(
            children: <Widget>[
              _buildTopBar(redactedLog, hasUnmasked),
              const TabBar(
                indicatorColor: Color(0xFF64D2FF),
                labelColor: Color(0xFF64D2FF),
                unselectedLabelColor: Colors.white60,
                dividerColor: Color(0xFF282E3A),
                tabs: <Widget>[
                  Tab(text: 'Overview'),
                  Tab(text: 'Request'),
                  Tab(text: 'Response'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: <Widget>[
                    _OverviewSubTab(
                      log: redactedLog,
                      onCopyText: (label, value) async {
                        await Clipboard.setData(ClipboardData(text: value));
                        if (mounted) {
                          _showToast('Copied $label');
                        }
                      },
                    ),
                    _PayloadSubTab(
                      headers: redactedLog.requestHeaders,
                      body: redactedLog.requestBody,
                      emptyBodyMessage: 'No request body.',
                    ),
                    _PayloadSubTab(
                      headers: redactedLog.responseHeaders,
                      body: redactedLog.responseBody,
                      emptyBodyMessage: 'No response body.',
                    ),
                  ],
                ),
              ),
            ],
          ),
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

  Widget _buildTopBar(NetworkLog log, bool hasUnmasked) {
    final statusText =
        log.statusCode?.toString() ??
        (log.errorMessage != null ? 'ERR' : 'PENDING');

    return Container(
      color: const Color(0xFF1C2029),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            tooltip: 'Back to list',
          ),
          Expanded(
            child: Text(
              '${log.method.toUpperCase()} • $statusText',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () => _copyCurl(unmasked: false),
            icon: const Icon(Icons.code_rounded, size: 16),
            label: const Text('Copy as cURL', style: TextStyle(fontSize: 12)),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF64D2FF),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
          ),
          if (hasUnmasked)
            CompositedTransformTarget(
              link: _curlMenuLink,
              child: OverlayPortal(
                controller: _curlMenuController,
                overlayChildBuilder: (context) {
                  return Stack(
                    children: <Widget>[
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: _curlMenuController.hide,
                        ),
                      ),
                      CompositedTransformFollower(
                        link: _curlMenuLink,
                        showWhenUnlinked: false,
                        targetAnchor: Alignment.bottomRight,
                        followerAnchor: Alignment.topRight,
                        child: Material(
                          color: const Color(0xFF222733),
                          elevation: 8,
                          borderRadius: BorderRadius.circular(8),
                          child: IntrinsicWidth(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                InkWell(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(8),
                                  ),
                                  onTap: () {
                                    _curlMenuController.hide();
                                    _copyCurl(unmasked: false);
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      'Copy as cURL (Masked)',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                                const Divider(
                                  height: 1,
                                  color: Color(0xFF2E3544),
                                ),
                                InkWell(
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(8),
                                  ),
                                  onTap: () {
                                    _curlMenuController.hide();
                                    _copyCurl(unmasked: true);
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      'Copy as cURL (Unmasked)',
                                      style: TextStyle(
                                        color: Colors.orangeAccent,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
                child: IconButton(
                  tooltip: 'Copy cURL options',
                  icon: const Icon(
                    Icons.arrow_drop_down_rounded,
                    color: Color(0xFF64D2FF),
                  ),
                  onPressed: _curlMenuController.toggle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OverviewSubTab extends StatelessWidget {
  const _OverviewSubTab({required this.log, required this.onCopyText});

  final NetworkLog log;
  final void Function(String label, String value) onCopyText;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(log.url);
    final statusColor = _statusColor(log);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF1C2029),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF282E3A)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _Badge(
                    label: log.method.toUpperCase(),
                    color: const Color(0xFF64D2FF),
                  ),
                  const SizedBox(width: 8),
                  _Badge(
                    label:
                        log.statusCode?.toString() ??
                        (log.errorMessage != null ? 'ERROR' : 'PENDING'),
                    color: statusColor,
                  ),
                  const Spacer(),
                  if (log.durationMs != null)
                    Text(
                      '${log.durationMs} ms',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(
                log.url,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => onCopyText('URL', log.url),
                  icon: const Icon(Icons.copy_rounded, size: 14),
                  label: const Text('Copy URL', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (log.errorMessage != null &&
            log.errorMessage!.isNotEmpty) ...<Widget>[
          _SectionCard(
            title: 'Error',
            accentColor: const Color(0xFFFF6B6B),
            child: SelectableText(
              log.errorMessage!,
              style: const TextStyle(
                color: Color(0xFFFF8A80),
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        _SectionCard(
          title: 'Details',
          child: Column(
            children: <Widget>[
              _KeyValueRow(label: 'Method', value: log.method.toUpperCase()),
              _KeyValueRow(
                label: 'Status',
                value: log.statusCode?.toString() ?? 'Pending / Error',
              ),
              if (uri != null && uri.host.isNotEmpty)
                _KeyValueRow(label: 'Host', value: uri.host),
              if (uri != null)
                _KeyValueRow(
                  label: 'Path',
                  value: uri.path.isEmpty ? '/' : uri.path,
                ),
              if (uri != null && uri.query.isNotEmpty)
                _KeyValueRow(label: 'Query', value: uri.query),
              _KeyValueRow(
                label: 'Started At',
                value: _formatTimestamp(log.startTime),
              ),
              _KeyValueRow(
                label: 'Duration',
                value: log.durationMs != null ? '${log.durationMs} ms' : 'N/A',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _statusColor(NetworkLog log) {
    if (log.isError) {
      return const Color(0xFFFF6B6B);
    }
    final code = log.statusCode;
    if (code == null) {
      return const Color(0xFFFFB74D);
    }
    if (code >= 200 && code < 300) {
      return const Color(0xFF4CAF50);
    }
    if (code >= 300 && code < 400) {
      return const Color(0xFFFFB74D);
    }
    return const Color(0xFFFF6B6B);
  }
}

class _PayloadSubTab extends StatelessWidget {
  const _PayloadSubTab({
    required this.headers,
    required this.body,
    required this.emptyBodyMessage,
  });

  final Map<String, dynamic>? headers;
  final dynamic body;
  final String emptyBodyMessage;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _SectionCard(
          title: 'Headers (${headers?.length ?? 0})',
          child: headers == null || headers!.isEmpty
              ? const Text(
                  'No headers.',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                )
              : Column(
                  children: headers!.entries
                      .map(
                        (entry) => _KeyValueRow(
                          label: entry.key,
                          value: entry.value?.toString() ?? 'null',
                        ),
                      )
                      .toList(growable: false),
                ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Body',
          child: _isEmptyBody(body)
              ? Text(
                  emptyBodyMessage,
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                )
              : JsonTreeViewer(data: body),
        ),
      ],
    );
  }

  bool _isEmptyBody(dynamic value) {
    if (value == null) {
      return true;
    }
    if (value is String && value.trim().isEmpty) {
      return true;
    }
    return false;
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
    this.accentColor,
  });

  final String title;
  final Widget child;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1C2029),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF282E3A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              color: accentColor ?? const Color(0xFF64D2FF),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 2,
            child: SelectableText(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: SelectableText(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Pure Flutter interactive JSON tree viewer supporting expand/collapse for
/// objects (`Map`) and arrays (`List`), with plain-text fallback when [data]
/// is not valid JSON.
class JsonTreeViewer extends StatefulWidget {
  /// Creates a [JsonTreeViewer].
  const JsonTreeViewer({
    super.key,
    required this.data,
    this.initialExpandDepth = 2,
  });

  /// Payload to render. Accepts a `Map`, `List`, JSON-encoded `String`, or
  /// plain text/primitive value.
  final dynamic data;

  /// Depth level up to which object and array nodes start expanded.
  final int initialExpandDepth;

  @override
  State<JsonTreeViewer> createState() => _JsonTreeViewerState();
}

class _JsonTreeViewerState extends State<JsonTreeViewer> {
  final Map<String, ValueNotifier<bool>> _nodeNotifiers =
      <String, ValueNotifier<bool>>{};
  final ValueNotifier<int> _treeGeneration = ValueNotifier<int>(0);
  late dynamic _parsedData;

  @override
  void initState() {
    super.initState();
    _parsedData = _parseJsonData(widget.data);
  }

  @override
  void dispose() {
    for (final notifier in _nodeNotifiers.values) {
      notifier.dispose();
    }
    _treeGeneration.dispose();
    super.dispose();
  }

  void _clearNodeNotifiers() {
    for (final notifier in _nodeNotifiers.values) {
      notifier.dispose();
    }
    _nodeNotifiers.clear();
  }

  dynamic _parseJsonData(dynamic raw) {
    if (raw is Map || raw is List) {
      return raw;
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map || decoded is List) {
            return decoded;
          }
        } on FormatException {
          return raw;
        }
      }
    }
    return raw;
  }

  @override
  void didUpdateWidget(covariant JsonTreeViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _clearNodeNotifiers();
      _parsedData = _parseJsonData(widget.data);
    }
  }

  ValueNotifier<bool> _notifierForNode(String path, int depth) {
    return _nodeNotifiers.putIfAbsent(
      path,
      () => ValueNotifier<bool>(depth < widget.initialExpandDepth),
    );
  }

  void _toggleNode(String path, int depth) {
    final notifier = _notifierForNode(path, depth);
    notifier.value = !notifier.value;
  }

  void _setAllExpanded(dynamic root, bool expanded) {
    _clearNodeNotifiers();
    _populateAll(root, 'root', expanded: expanded);
    _treeGeneration.value += 1;
  }

  void _populateAll(dynamic node, String path, {required bool expanded}) {
    if (node is Map) {
      _nodeNotifiers[path] = ValueNotifier<bool>(expanded);
      node.forEach((key, value) {
        _populateAll(value, '$path.$key', expanded: expanded);
      });
    } else if (node is List) {
      _nodeNotifiers[path] = ValueNotifier<bool>(expanded);
      for (var i = 0; i < node.length; i++) {
        _populateAll(node[i], '$path[$i]', expanded: expanded);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _parsedData;
    if (parsed is! Map && parsed is! List) {
      final text = parsed?.toString() ?? '(empty)';
      return SelectableText(
        text.isEmpty ? '(empty)' : text,
        style: const TextStyle(
          color: Colors.white70,
          fontFamily: 'monospace',
          fontSize: 12,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton(
              onPressed: () => _setAllExpanded(parsed, true),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Expand all',
                style: TextStyle(fontSize: 11, color: Color(0xFF64D2FF)),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => _setAllExpanded(parsed, false),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Collapse all',
                style: TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ValueListenableBuilder<int>(
          valueListenable: _treeGeneration,
          builder: (context, generation, _) {
            return KeyedSubtree(
              key: ValueKey<int>(generation),
              child: _buildNode(
                keyLabel: null,
                value: parsed,
                path: 'root',
                depth: 0,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildNode({
    required String? keyLabel,
    required dynamic value,
    required String path,
    required int depth,
  }) {
    if (value is Map) {
      return _buildContainerNode(
        keyLabel: keyLabel,
        path: path,
        depth: depth,
        openBrace: '{',
        closeBrace: '}',
        summary: '${value.length} ${value.length == 1 ? 'key' : 'keys'}',
        isEmpty: value.isEmpty,
        childrenBuilder: () => value.entries
            .map(
              (entry) => _buildNode(
                keyLabel: entry.key.toString(),
                value: entry.value,
                path: '$path.${entry.key}',
                depth: depth + 1,
              ),
            )
            .toList(growable: false),
      );
    }

    if (value is List) {
      return _buildContainerNode(
        keyLabel: keyLabel,
        path: path,
        depth: depth,
        openBrace: '[',
        closeBrace: ']',
        summary: '${value.length} ${value.length == 1 ? 'item' : 'items'}',
        isEmpty: value.isEmpty,
        childrenBuilder: () => <Widget>[
          for (var i = 0; i < value.length; i++)
            _buildNode(
              keyLabel: '[$i]',
              value: value[i],
              path: '$path[$i]',
              depth: depth + 1,
            ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.only(left: depth == 0 ? 0 : 18, top: 2, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (keyLabel != null) ...<Widget>[
            Text(
              '$keyLabel: ',
              style: const TextStyle(
                color: Color(0xFF64D2FF),
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ],
          Expanded(
            child: SelectableText(
              _formatLeafValue(value),
              style: TextStyle(
                color: _leafColor(value),
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContainerNode({
    required String? keyLabel,
    required String path,
    required int depth,
    required String openBrace,
    required String closeBrace,
    required String summary,
    required bool isEmpty,
    required List<Widget> Function() childrenBuilder,
  }) {
    final expandedNotifier = _notifierForNode(path, depth);

    return Padding(
      padding: EdgeInsets.only(left: depth == 0 ? 0 : 12, top: 2, bottom: 2),
      child: ValueListenableBuilder<bool>(
        valueListenable: expandedNotifier,
        builder: (context, isExpanded, _) {
          final expanded = !isEmpty && isExpanded;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              InkWell(
                onTap: isEmpty ? null : () => _toggleNode(path, depth),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        isEmpty
                            ? Icons.remove
                            : (expanded
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_right_rounded),
                        size: 16,
                        color: Colors.white54,
                      ),
                      const SizedBox(width: 2),
                      if (keyLabel != null)
                        Text(
                          '$keyLabel: ',
                          style: const TextStyle(
                            color: Color(0xFF64D2FF),
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      Text(
                        expanded
                            ? openBrace
                            : '$openBrace ${isEmpty ? '' : '$summary '}$closeBrace',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (expanded) ...<Widget>[
                Container(
                  margin: const EdgeInsets.only(left: 7),
                  padding: const EdgeInsets.only(left: 6),
                  decoration: const BoxDecoration(
                    border: Border(
                      left: BorderSide(color: Color(0xFF2E3544), width: 1),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: childrenBuilder(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 18),
                  child: Text(
                    closeBrace,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  String _formatLeafValue(dynamic value) {
    if (value == null) {
      return 'null';
    }
    if (value is String) {
      return '"$value"';
    }
    return value.toString();
  }

  Color _leafColor(dynamic value) {
    if (value == null) {
      return Colors.white38;
    }
    if (value is String) {
      return const Color(0xFF81C784);
    }
    if (value is num) {
      return const Color(0xFFFFB74D);
    }
    if (value is bool) {
      return const Color(0xFFCE93D8);
    }
    return Colors.white70;
  }
}

String _formatTimestamp(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  final s = dt.second.toString().padLeft(2, '0');
  final ms = dt.millisecond.toString().padLeft(3, '0');
  return '$h:$m:$s.$ms';
}
