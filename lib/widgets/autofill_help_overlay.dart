import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../generated/l10n.dart';
import '../logging/logger.dart';

const _seenKey = 'autofillHelpSeen';

/// Shows a one-time explanation of the Android autofill entry selector the first time it appears.
///
/// Storage problems never block autofill: if the seen flag cannot be read the help is treated as already seen
/// and not shown, and a failure to save the flag just means it may be shown again next time.
class AutofillHelpOverlay extends StatefulWidget {
  const AutofillHelpOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<AutofillHelpOverlay> createState() => _AutofillHelpOverlayState();
}

class _AutofillHelpOverlayState extends State<AutofillHelpOverlay> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSeenFlag());
  }

  Future<void> _loadSeenFlag() async {
    var seen = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      seen = prefs.getBool(_seenKey) ?? false;
    } catch (_) {
      l.w('Could not read autofill help state; not showing the help');
    }
    if (!seen && mounted) setState(() => _visible = true);
  }

  void _dismiss() {
    if (!_visible) return;
    setState(() => _visible = false);
    unawaited(_markSeen());
  }

  Future<void> _markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_seenKey, true);
    } catch (_) {
      l.w('Could not save autofill help state');
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Stack(
      children: [
        widget.child,
        if (_visible) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _dismiss,
              child: const ColoredBox(color: Colors.black54),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: GestureDetector(
                  // Taps on the card itself must not reach the scrim behind it
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(str.autofillHelpTitle, style: theme.textTheme.titleLarge),
                          const SizedBox(height: 16),
                          _bullet(str.autofillHelpMatching, theme),
                          const SizedBox(height: 8),
                          _bullet(str.autofillHelpOther, theme),
                          const SizedBox(height: 8),
                          _bullet(str.autofillHelpTools, theme),
                          const SizedBox(height: 20),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton(onPressed: _dismiss, child: Text(str.autofillHelpDismiss)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _bullet(String text, ThemeData theme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text('•', style: theme.textTheme.bodyLarge),
        ),
        Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
      ],
    );
  }
}
