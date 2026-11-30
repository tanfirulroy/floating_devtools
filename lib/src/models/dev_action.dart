import 'dart:async';

import 'package:flutter/widgets.dart';

/// Represents a quick action button displayed in the Tools tab of the inspector.
class DevAction {
  /// Creates a [DevAction] quick tool button.
  const DevAction({
    required this.label,
    required this.onPressed,
    this.description,
    this.icon,
  });

  /// Short button title shown in the Tools tab.
  final String label;

  /// Optional subtitle explaining what the action does.
  final String? description;

  /// Optional icon displayed next to [label].
  final IconData? icon;

  /// Callback invoked when the user taps this action.
  final FutureOr<void> Function() onPressed;
}

/// Represents a user-defined custom tab displayed inside the inspector modal.
class DevCustomTab {
  /// Creates a [DevCustomTab] with a [title] and content [builder].
  const DevCustomTab({required this.title, required this.builder, this.icon});

  /// Tab label shown in the inspector tab bar.
  final String title;

  /// Optional icon displayed alongside [title] in the tab bar.
  final IconData? icon;

  /// Builder invoked to render the tab's content when selected.
  final WidgetBuilder builder;
}
