import 'dart:async';

import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kprpc/session/secure_session.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the code of a Kee pairing (plan K4 step 3). The code is a secret until the user types it into Kee, so it is
/// only ever shown here. The dialog closes by itself when the pairing ends for any reason (success, timeout, cancel or
/// the connection closing). Cancelling, and the back button, cancel the pairing; the dialog then closes when it has ended.
class KprpcPairingDialog extends StatefulWidget {
  const KprpcPairingDialog({super.key, required this.request});

  final KprpcPairingRequest request;

  @override
  State<KprpcPairingDialog> createState() => _KprpcPairingDialogState();
}

class _KprpcPairingDialogState extends State<KprpcPairingDialog> {
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void initState() {
    super.initState();
    // done never completes with an error, and it completes at once when the pairing has already ended.
    unawaited(widget.request.done.then((_) => _close()));
  }

  void _close() {
    final route = _route;
    if (!mounted || route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    // A pop completes the future that showed the dialog. Only a route that is not on top needs removing.
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  void _cancel() {
    widget.request.cancel();
    // The button turns off once the cancel is requested; the dialog itself closes when the pairing has ended.
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final request = widget.request;
    final cautionStyle = TextStyle(color: theme.colorScheme.error);
    final hasName = request.clientDisplayName.isNotEmpty;
    final hasDescription = request.clientDisplayDescription.isNotEmpty;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !request.cancelRequested) _cancel();
      },
      child: AlertDialog(
        title: Text(str.keePairingTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Both texts are sanitised by the session. An empty one is a warning sign, so it is shown as a caution.
            if (hasName)
              Text(request.clientDisplayName, style: theme.textTheme.titleMedium)
            else
              Text(
                str.keePairingUnnamedClient,
                style: theme.textTheme.titleMedium?.merge(cautionStyle) ?? cautionStyle,
              ),
            if (hasDescription)
              Text(request.clientDisplayDescription)
            else
              Text(str.keePairingNoDescription, style: cautionStyle),
            const SizedBox(height: 16),
            Text(str.keePairingExplanation),
            const SizedBox(height: 16),
            Center(
              child: SelectableText(
                request.pairingCode,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(fontFamily: 'monospace', letterSpacing: 2),
              ),
            ),
          ],
        ),
        actions: [TextButton(onPressed: request.cancelRequested ? null : _cancel, child: Text(str.alertCancel))],
      ),
    );
  }
}
