import 'package:flutter/material.dart';

import '../../controller/floating_devtools_controller.dart';
import '../../models/dev_action.dart';

/// Developer tools tab displaying live **Device & Screen Info** (from
/// `MediaQuery` and `Theme`) alongside user-defined **Quick Actions**
/// ([DevAction]) and log-clearing utilities.
class ToolsTab extends StatelessWidget {
  /// Creates a [ToolsTab].
  const ToolsTab({
    super.key,
    required this.controller,
    this.actions = const <DevAction>[],
    this.appTheme,
  });

  /// Controller used for built-in log management actions.
  final FloatingDevToolsController controller;

  /// Quick action buttons configured on [FloatingDevTools].
  final List<DevAction> actions;

  /// Optional host application [ThemeData] used to report the app's actual
  /// theme mode and target platform even when rendered inside the dark
  /// inspector overlay. Falls back to `Theme.of(context)` when `null`.
  final ThemeData? appTheme;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final resolvedTheme = appTheme ?? Theme.of(context);

    final size = mediaQuery.size;
    final screenSizeText =
        '${size.width.toStringAsFixed(0)} x ${size.height.toStringAsFixed(0)}';
    final dprText = mediaQuery.devicePixelRatio.toStringAsFixed(2);
    final textScaleText =
        '${mediaQuery.textScaler.scale(1.0).toStringAsFixed(2)}x';
    final platformText = _formatPlatform(resolvedTheme.platform);
    final themeModeText = resolvedTheme.brightness == Brightness.dark
        ? 'Dark'
        : 'Light';

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        const _SectionHeader(title: 'Device & Screen Info'),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF1C2029),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF282E3A)),
          ),
          child: Column(
            children: <Widget>[
              _InfoRow(
                icon: Icons.aspect_ratio_rounded,
                label: 'Screen Size',
                value: screenSizeText,
              ),
              _InfoRow(
                icon: Icons.high_quality_rounded,
                label: 'Device Pixel Ratio',
                value: dprText,
              ),
              _InfoRow(
                icon: Icons.text_fields_rounded,
                label: 'Text Scaler',
                value: textScaleText,
              ),
              _InfoRow(
                icon: Icons.devices_rounded,
                label: 'Platform',
                value: platformText,
              ),
              _InfoRow(
                icon: resolvedTheme.brightness == Brightness.dark
                    ? Icons.dark_mode_rounded
                    : Icons.light_mode_rounded,
                label: 'Theme Mode',
                value: themeModeText,
                showDivider: false,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'Quick Actions'),
        if (actions.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF1C2029),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF282E3A)),
            ),
            child: const Text(
              'No quick actions configured. Pass DevAction items to '
              'FloatingDevTools.actions (e.g. switch environment, reset '
              'onboarding, or simulate token expiry).',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          )
        else
          for (final action in actions)
            Card(
              color: const Color(0xFF1C2029),
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: Color(0xFF282E3A)),
              ),
              child: ListTile(
                leading: Icon(
                  action.icon ?? Icons.flash_on_rounded,
                  color: const Color(0xFF64D2FF),
                ),
                title: Text(
                  action.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                subtitle: action.description != null
                    ? Text(
                        action.description!,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      )
                    : null,
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white38,
                ),
                onTap: () => action.onPressed(),
              ),
            ),
        const SizedBox(height: 16),
        const _SectionHeader(title: 'Inspector Utilities'),
        Card(
          color: const Color(0xFF1C2029),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xFF282E3A)),
          ),
          child: ListTile(
            leading: const Icon(
              Icons.cleaning_services_rounded,
              color: Colors.white70,
            ),
            title: const Text(
              'Clear All Logs',
              style: TextStyle(color: Colors.white, fontSize: 14),
            ),
            subtitle: const Text(
              'Removes all recorded network and console entries.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            onTap: () {
              controller.clearNetworkLogs();
              controller.clearConsoleLogs();
            },
          ),
        ),
      ],
    );
  }

  String _formatPlatform(TargetPlatform platform) {
    return switch (platform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF64D2FF),
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 16, color: Colors.white54),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(height: 1, color: Color(0xFF282E3A)),
      ],
    );
  }
}
