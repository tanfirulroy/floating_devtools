import 'package:flutter/material.dart';

import '../adapters/storage_adapter.dart';
import '../controller/floating_devtools_controller.dart';
import '../models/dev_action.dart';
import 'draggable_bubble.dart';
import 'inspector_modal.dart';

/// Wraps an application widget (typically via `MaterialApp.builder`) to provide
/// an in-app floating developer bubble and inspector panel.
///
/// When [enabled] is `false` (for example, `!kReleaseMode` in release builds),
/// [FloatingDevTools] immediately returns [child] untouched without attaching
/// any [Overlay], [Stack], or controller listener.
class FloatingDevTools extends StatefulWidget {
  /// Creates a [FloatingDevTools] wrapper.
  const FloatingDevTools({
    super.key,
    required this.controller,
    required this.child,
    this.enabled = true,
    this.actions = const <DevAction>[],
    this.customTabs = const <DevCustomTab>[],
    this.storageAdapters = const <DevStorageAdapter>[],
  });

  /// Controller storing network logs, console logs, and unread error state.
  final FloatingDevToolsController controller;

  /// The application widget tree rendered beneath the floating inspector.
  final Widget? child;

  /// Whether the floating developer tools overlay is active.
  ///
  /// When `false`, [child] is returned directly with zero overhead or listeners.
  final bool enabled;

  /// Optional quick action buttons shown inside the Tools tab.
  final List<DevAction> actions;

  /// Optional custom tabs appended to the inspector modal.
  final List<DevCustomTab> customTabs;

  /// Optional storage adapters displayed inside the Storage Explorer tab.
  final List<DevStorageAdapter> storageAdapters;

  @override
  State<FloatingDevTools> createState() => _FloatingDevToolsState();
}

class _FloatingDevToolsState extends State<FloatingDevTools> {
  final ValueNotifier<bool> _isModalOpen = ValueNotifier<bool>(false);

  @override
  void didUpdateWidget(covariant FloatingDevTools oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _isModalOpen.value) {
      _isModalOpen.value = false;
    }
  }

  @override
  void dispose() {
    _isModalOpen.dispose();
    super.dispose();
  }

  void _openModal() {
    widget.controller.markErrorsAsRead();
    _isModalOpen.value = true;
  }

  void _closeModal() {
    _isModalOpen.value = false;
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child ?? const SizedBox.shrink();
    if (!widget.enabled) {
      return child;
    }

    return ValueListenableBuilder<bool>(
      valueListenable: _isModalOpen,
      child: child,
      builder: (context, isModalOpen, cachedChild) {
        return Stack(
          children: <Widget>[
            cachedChild!,
            Positioned.fill(
              child: Offstage(
                offstage: isModalOpen,
                child: TickerMode(
                  enabled: !isModalOpen,
                  child: DraggableBubble(
                    unreadErrorCountListenable:
                        widget.controller.unreadErrorCountListenable,
                    onTap: _openModal,
                  ),
                ),
              ),
            ),
            if (isModalOpen)
              Positioned.fill(
                child: Overlay(
                  initialEntries: <OverlayEntry>[
                    OverlayEntry(
                      builder: (context) => InspectorModal(
                        controller: widget.controller,
                        actions: widget.actions,
                        customTabs: widget.customTabs,
                        storageAdapters: widget.storageAdapters,
                        onClose: _closeModal,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
