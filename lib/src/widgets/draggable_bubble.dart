import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// A floating, draggable developer bubble that snaps to the nearest horizontal
/// screen edge when released and respects [SafeArea] insets.
class DraggableBubble extends StatefulWidget {
  /// Creates a [DraggableBubble].
  const DraggableBubble({
    super.key,
    required this.onTap,
    this.unreadErrorCountListenable,
    this.hasUnreadErrors = false,
    this.unreadErrorCount = 0,
    this.bubbleSize = 52.0,
    this.edgeMargin = 12.0,
  });

  /// Callback invoked when the user taps the bubble.
  final VoidCallback onTap;

  /// Granular listenable driving the unread error badge without rebuilding the
  /// bubble container or surrounding widget tree.
  final ValueListenable<int>? unreadErrorCountListenable;

  /// Fallback flag when [unreadErrorCountListenable] is not provided.
  final bool hasUnreadErrors;

  /// Fallback count when [unreadErrorCountListenable] is not provided.
  final int unreadErrorCount;

  /// Diameter of the circular bubble in logical pixels.
  final double bubbleSize;

  /// Minimum inset from the safe area edges.
  final double edgeMargin;

  @override
  State<DraggableBubble> createState() => _DraggableBubbleState();
}

class _DraggableBubbleState extends State<DraggableBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _snapController;
  final ValueNotifier<Offset?> _positionNotifier = ValueNotifier<Offset?>(null);
  Animation<double>? _snapAnimationX;

  bool _snappedToLeft = false;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _snapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onSnapTick);
  }

  @override
  void dispose() {
    _snapController.removeListener(_onSnapTick);
    _snapController.dispose();
    _positionNotifier.dispose();
    super.dispose();
  }

  void _onSnapTick() {
    final animation = _snapAnimationX;
    final current = _positionNotifier.value;
    if (animation == null || current == null) {
      return;
    }
    _positionNotifier.value = Offset(animation.value, current.dy);
  }

  _BubbleBounds _computeBounds(BoxConstraints constraints, EdgeInsets padding) {
    final minX = padding.left + widget.edgeMargin;
    final maxX = math.max(
      minX,
      constraints.maxWidth -
          padding.right -
          widget.edgeMargin -
          widget.bubbleSize,
    );
    final minY = padding.top + widget.edgeMargin;
    final maxY = math.max(
      minY,
      constraints.maxHeight -
          padding.bottom -
          widget.edgeMargin -
          widget.bubbleSize,
    );
    return _BubbleBounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY);
  }

  Offset _resolvePosition(Offset? current, _BubbleBounds bounds) {
    if (current == null) {
      final initialY = bounds.minY + (bounds.maxY - bounds.minY) * 0.72;
      final initialX = _snappedToLeft ? bounds.minX : bounds.maxX;
      return Offset(initialX, initialY.clamp(bounds.minY, bounds.maxY));
    }

    final clampedY = current.dy.clamp(bounds.minY, bounds.maxY);
    if (_isDragging || _snapController.isAnimating) {
      return Offset(current.dx.clamp(bounds.minX, bounds.maxX), clampedY);
    }

    final snappedX = _snappedToLeft ? bounds.minX : bounds.maxX;
    return Offset(snappedX, clampedY);
  }

  void _onPanStart(DragStartDetails details, _BubbleBounds bounds) {
    _snapController.stop();
    _isDragging = true;
    _positionNotifier.value ??= _resolvePosition(
      _positionNotifier.value,
      bounds,
    );
  }

  void _onPanUpdate(DragUpdateDetails details, _BubbleBounds bounds) {
    final current = _resolvePosition(_positionNotifier.value, bounds);
    _positionNotifier.value = Offset(
      (current.dx + details.delta.dx).clamp(bounds.minX, bounds.maxX),
      (current.dy + details.delta.dy).clamp(bounds.minY, bounds.maxY),
    );
  }

  void _onPanEnd(
    DragEndDetails details,
    BoxConstraints constraints,
    _BubbleBounds bounds,
  ) {
    final current = _resolvePosition(_positionNotifier.value, bounds);
    _isDragging = false;
    final centerX = current.dx + widget.bubbleSize / 2;
    final snapLeft = centerX < constraints.maxWidth / 2;
    _snappedToLeft = snapLeft;

    final targetX = snapLeft ? bounds.minX : bounds.maxX;
    _snapAnimationX = Tween<double>(begin: current.dx, end: targetX).animate(
      CurvedAnimation(parent: _snapController, curve: Curves.easeOutCubic),
    );
    _snapController
      ..reset()
      ..forward();
  }

  Widget _buildBadgeAwareContent() {
    final listenable = widget.unreadErrorCountListenable;
    if (listenable == null) {
      return _BubbleVisual(
        bubbleSize: widget.bubbleSize,
        hasUnreadErrors: widget.hasUnreadErrors,
        unreadErrorCount: widget.unreadErrorCount,
        onTap: widget.onTap,
      );
    }

    return ValueListenableBuilder<int>(
      valueListenable: listenable,
      builder: (context, count, _) {
        return _BubbleVisual(
          bubbleSize: widget.bubbleSize,
          hasUnreadErrors: count > 0,
          unreadErrorCount: count,
          onTap: widget.onTap,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final safePadding = MediaQuery.paddingOf(context);
    final bubbleContent = _buildBadgeAwareContent();

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = _computeBounds(constraints, safePadding);

        return ValueListenableBuilder<Offset?>(
          valueListenable: _positionNotifier,
          child: RepaintBoundary(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (details) => _onPanStart(details, bounds),
              onPanUpdate: (details) => _onPanUpdate(details, bounds),
              onPanEnd: (details) => _onPanEnd(details, constraints, bounds),
              child: bubbleContent,
            ),
          ),
          builder: (context, rawPosition, gestureChild) {
            final resolved = _resolvePosition(rawPosition, bounds);
            return Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned(
                  left: resolved.dx,
                  top: resolved.dy,
                  width: widget.bubbleSize,
                  height: widget.bubbleSize,
                  child: Semantics(
                    button: true,
                    label: 'Open Floating DevTools inspector',
                    child: gestureChild!,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _BubbleVisual extends StatelessWidget {
  const _BubbleVisual({
    required this.bubbleSize,
    required this.hasUnreadErrors,
    required this.unreadErrorCount,
    required this.onTap,
  });

  final double bubbleSize;
  final bool hasUnreadErrors;
  final int unreadErrorCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Material(
          color: const Color(0xFF1E222A),
          elevation: 6,
          shape: const CircleBorder(
            side: BorderSide(color: Color(0xFF3A4150), width: 1.5),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            splashFactory: InkSplash.splashFactory,
            onTap: onTap,
            child: Center(
              child: Icon(
                Icons.bug_report_rounded,
                color: hasUnreadErrors
                    ? const Color(0xFFFF6B6B)
                    : const Color(0xFF64D2FF),
                size: bubbleSize * 0.5,
              ),
            ),
          ),
        ),
        if (hasUnreadErrors)
          Positioned(
            top: -2,
            right: -2,
            child: _ErrorBadge(count: unreadErrorCount),
          ),
      ],
    );
  }
}

class _BubbleBounds {
  const _BubbleBounds({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
  });

  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
}

class _ErrorBadge extends StatelessWidget {
  const _ErrorBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFFE53935),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white, width: 1.5),
      ),
      alignment: Alignment.center,
      child: count > 0
          ? Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                height: 1.1,
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
