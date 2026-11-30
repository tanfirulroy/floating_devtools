import '../controller/floating_devtools_controller.dart';

/// Stub `dart:io` wrapper for platforms where `dart:io` is unavailable
/// (such as Flutter Web).
///
/// On Web, use [DevToolsNetworkLogger] directly with `Dio` or `package:http`.
class DevToolsHttpClientWrapper {
  /// Throws [UnsupportedError] on platforms without `dart:io`.
  DevToolsHttpClientWrapper(
    FloatingDevToolsController controller, {
    Object? innerClient,
    int maxBodyCaptureBytes = 524288,
  }) {
    throw UnsupportedError(
      'DevToolsHttpClientWrapper requires dart:io. '
      'Use DevToolsNetworkLogger on web platforms.',
    );
  }
}
