import 'package:material_ui/material_ui.dart';

import '../logging/log_console.dart';
import '../widgets/help.dart';
import '../widgets/import_export.dart';
import '../widgets/password_preset_manager.dart';

// These screens used to be loaded on demand on the web. That saved about 123 KB in the JavaScript fallback and nothing in
// the Wasm build, and cost a way for a screen not to open (a failed or hung load), so they are linked in like every other
// screen and work whenever the app does, offline included.

Widget logConsolePage() => LogConsole();

Widget importExportPage() => const ImportExportWidget();

Widget passwordPresetManagerPage() => const PasswordPresetManagerWidget();

Widget helpPage() => const HelpWidget();
