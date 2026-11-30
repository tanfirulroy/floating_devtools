/// In-app floating developer inspector with zero external dependencies.
///
/// Wrap your app inside `MaterialApp.builder` with [FloatingDevTools] and
/// manage logs via [FloatingDevToolsController].
library;

export 'src/adapters/http_client_wrapper.dart';
export 'src/adapters/storage_adapter.dart';
export 'src/controller/floating_devtools_controller.dart';
export 'src/models/console_log.dart';
export 'src/models/dev_action.dart';
export 'src/models/network_log.dart';
export 'src/widgets/floating_devtools.dart';
export 'src/widgets/tabs/console_tab.dart';
export 'src/widgets/tabs/network_detail_view.dart';
export 'src/widgets/tabs/network_tab.dart';
export 'src/widgets/tabs/storage_tab.dart';
export 'src/widgets/tabs/tools_tab.dart';
