import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../adapters/storage_adapter.dart';
import '../controller/floating_devtools_controller.dart';
import '../models/dev_action.dart';
import 'tabs/console_tab.dart';
import 'tabs/network_tab.dart';
import 'tabs/storage_tab.dart';
import 'tabs/tools_tab.dart';

/// In-app inspector overlay panel displaying Network logs, Console logs,
/// quick developer Tools, Storage Explorer, and optional user-defined
/// [customTabs].
class InspectorModal extends StatefulWidget {
  /// Creates an [InspectorModal].
  const InspectorModal({
    super.key,
    required this.controller,
    required this.onClose,
    this.actions = const <DevAction>[],
    this.customTabs = const <DevCustomTab>[],
    this.storageAdapters = const <DevStorageAdapter>[],
  });

  /// Controller providing network and console logs.
  final FloatingDevToolsController controller;

  /// Callback invoked when the user closes the modal.
  final VoidCallback onClose;

  /// Quick action buttons displayed in the Tools tab.
  final List<DevAction> actions;

  /// Additional custom tabs appended after Network, Console, Tools, and Storage.
  final List<DevCustomTab> customTabs;

  /// Storage backends displayed in the Storage Explorer tab.
  final List<DevStorageAdapter> storageAdapters;

  @override
  State<InspectorModal> createState() => _InspectorModalState();
}

class _InspectorModalState extends State<InspectorModal> {
  static final ThemeData _inspectorTheme = _createInspectorTheme();

  static ThemeData _createInspectorTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: const Color(0xFF14171D),
      // Avoid InkSparkle fragment shader compilation stutter on first open.
      splashFactory: InkSplash.splashFactory,
      colorScheme: base.colorScheme.copyWith(
        primary: const Color(0xFF64D2FF),
        surface: const Color(0xFF1C2029),
      ),
    );
  }

  final ValueNotifier<bool> _contentReady = ValueNotifier<bool>(false);
  final ValueNotifier<double> _dragOffsetY = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    // Paint the sheet shell immediately on the first frame, then mount the
    // heavier TabBarView (TextField, ListView, etc.) on the next frame so the
    // first tap feels instantaneous.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _contentReady.value = true;
      }
    });
  }

  @override
  void dispose() {
    _contentReady.dispose();
    _dragOffsetY.dispose();
    super.dispose();
  }

  void _onSheetDragUpdate(DragUpdateDetails details) {
    final next = _dragOffsetY.value + details.delta.dy;
    _dragOffsetY.value = next < 0 ? 0 : next;
  }

  void _onSheetDragEnd(DragEndDetails details, double sheetHeight) {
    final velocity = details.primaryVelocity ?? 0;
    final dismissThreshold = (sheetHeight * 0.22).clamp(90.0, 200.0);
    if (_dragOffsetY.value >= dismissThreshold || velocity > 500) {
      widget.onClose();
      return;
    }
    _dragOffsetY.value = 0;
  }

  void _onSheetDragCancel() {
    _dragOffsetY.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    final totalTabs = 4 + widget.customTabs.length;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final safePadding = MediaQuery.paddingOf(context);
    final appTheme = Theme.of(context);

    final sheetHeight = screenHeight * 0.84;

    final sheetContent = Container(
      height: sheetHeight,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFF14171D),
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      padding: EdgeInsets.only(bottom: safePadding.bottom),
      child: DefaultTabController(
        length: totalTabs,
        child: Theme(
          data: _inspectorTheme,
          child: Column(
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: _onSheetDragUpdate,
                onVerticalDragEnd: (details) =>
                    _onSheetDragEnd(details, sheetHeight),
                onVerticalDragCancel: _onSheetDragCancel,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[_buildHeader(), _buildTabBar()],
                ),
              ),
              const Divider(height: 1, color: Color(0xFF282E3A)),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _contentReady,
                  builder: (context, isReady, _) {
                    if (!isReady) {
                      return const SizedBox.shrink();
                    }
                    return TabBarView(
                      children: <Widget>[
                        NetworkTab(controller: widget.controller),
                        ConsoleTab(controller: widget.controller),
                        ToolsTab(
                          controller: widget.controller,
                          actions: widget.actions,
                          appTheme: appTheme,
                        ),
                        StorageTab(
                          controller: widget.controller,
                          adapters: widget.storageAdapters,
                        ),
                        for (final customTab in widget.customTabs)
                          Builder(builder: customTab.builder),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: RepaintBoundary(child: sheetContent),
      builder: (context, t, cachedSheet) {
        return ColoredBox(
          color: Colors.black.withValues(alpha: 0.54 * t),
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onClose,
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionalTranslation(
                      translation: Offset(0, (1 - t) * 0.16),
                      child: ValueListenableBuilder<double>(
                        valueListenable: _dragOffsetY,
                        child: cachedSheet,
                        builder: (context, dragY, sheetChild) {
                          return Transform.translate(
                            offset: Offset(0, dragY),
                            child: sheetChild,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Column(
        children: <Widget>[
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF3E4656),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            children: <Widget>[
              const Icon(
                Icons.bug_report_rounded,
                color: Color(0xFF64D2FF),
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Floating DevTools',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: widget.onClose,
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
                tooltip: 'Close',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    return TabBar(
      isScrollable: widget.customTabs.isNotEmpty,
      tabAlignment: widget.customTabs.isNotEmpty
          ? TabAlignment.start
          : TabAlignment.fill,
      labelPadding: const EdgeInsets.symmetric(horizontal: 10),
      indicatorColor: const Color(0xFF64D2FF),
      labelColor: const Color(0xFF64D2FF),
      unselectedLabelColor: Colors.white60,
      dividerColor: Colors.transparent,
      tabs: <Widget>[
        const Tab(text: 'Network'),
        const Tab(text: 'Console'),
        const Tab(text: 'Tools'),
        const Tab(text: 'Storage'),
        for (final customTab in widget.customTabs)
          Tab(
            text: customTab.title,
            icon: customTab.icon != null
                ? Icon(customTab.icon, size: 16)
                : null,
          ),
      ],
    );
  }
}
