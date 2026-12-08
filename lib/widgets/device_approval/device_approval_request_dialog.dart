import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';
import 'package:keevault/device_approval/device_approval_relays.dart';
import 'package:keevault/device_approval/device_approval_requester.dart';
import 'package:keevault/generated/l10n.dart';

/// Asks the user's phone to approve this locked app's sign-in. Pops with the [DeviceApprovalPayload] once the phone has
/// approved, or with null when the user cancels, closes it after a failure, or it cannot start.
///
/// The code shown here is the one the user types into the phone. The phone never shows it.
class DeviceApprovalRequestDialog extends StatefulWidget {
  const DeviceApprovalRequestDialog({
    super.key,
    required this.emailHashed,
    required this.expectedUserId,
    this.pollInterval = const Duration(seconds: 2),
  });

  final String emailHashed;
  final String expectedUserId;

  /// How often the relay is polled. Tests shorten it.
  final Duration pollInterval;

  @override
  State<DeviceApprovalRequestDialog> createState() => _DeviceApprovalRequestDialogState();
}

enum _Phase { starting, waiting, code, failed }

class _DeviceApprovalRequestDialogState extends State<DeviceApprovalRequestDialog> {
  _Phase _phase = _Phase.starting;
  DeviceApprovalSession? _session;
  String? _code;
  String? _failure;

  /// Set once the user has cancelled (or the dialog has gone), so a late start or result does nothing.
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _cancelled = true;
    unawaited(_session?.cancel());
    super.dispose();
  }

  /// What the phone's list shows for this request. Web says only "web" as its operating system.
  String get _deviceDescription => '${EnvironmentConfig.diagnosticsAppName} on ${KeeVaultPlatform.operatingSystem}';

  Future<void> _start() async {
    final requester = DeviceApprovalRequester(DeviceApprovalRelays.instance, pollInterval: widget.pollInterval);
    final DeviceApprovalSession session;
    try {
      session = await requester.start(
        emailHashed: widget.emailHashed,
        expectedUserId: widget.expectedUserId,
        deviceDescription: _deviceDescription,
      );
    } on DeviceApprovalException catch (e) {
      _fail(e.code);
      return;
    }
    if (_cancelled || !mounted) {
      unawaited(session.cancel());
      return;
    }
    _session = session;
    setState(() => _phase = _Phase.waiting);

    // The code completes once the phone accepts. A failure before that also fails [DeviceApprovalSession.result],
    // which handles it, so the code's error is not needed here.
    unawaited(
      session.code.then((code) {
        if (!mounted || _cancelled) return;
        setState(() {
          _code = code;
          _phase = _Phase.code;
        });
      }, onError: (Object _) {}),
    );
    unawaited(
      session.result.then(
        (payload) {
          if (!mounted || _cancelled) return;
          Navigator.of(context).pop<DeviceApprovalPayload>(payload);
        },
        onError: (Object error) {
          if (error is DeviceApprovalException) {
            _fail(error.code);
          } else {
            _fail('error');
          }
        },
      ),
    );
  }

  void _fail(String code) {
    if (_cancelled || !mounted) return;
    setState(() {
      _phase = _Phase.failed;
      _failure = _failureMessage(S.of(context), code);
    });
  }

  String _failureMessage(S str, String code) {
    switch (code) {
      case 'denied':
        return str.deviceApprovalDenied;
      case 'expired':
        return str.deviceApprovalExpired;
      case 'wrong-user':
      case 'corrupt':
      case 'commitment-mismatch':
        return str.deviceApprovalFailed;
      default:
        return str.deviceApprovalUnavailable;
    }
  }

  void _cancel() {
    _cancelled = true;
    unawaited(_session?.cancel());
    Navigator.of(context).pop<DeviceApprovalPayload>(null);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final failed = _phase == _Phase.failed;

    final Widget content;
    switch (_phase) {
      case _Phase.starting:
        content = const Center(child: CircularProgressIndicator());
      case _Phase.waiting:
        content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(str.deviceApprovalOpenPhone), const SizedBox(height: 16), const LinearProgressIndicator()],
        );
      case _Phase.code:
        content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(str.deviceApprovalTypeCode),
            const SizedBox(height: 16),
            Center(
              child: SelectableText(
                formatApprovalCode(_code ?? ''),
                style: theme.textTheme.displayMedium?.copyWith(
                  fontFamily: 'monospace',
                  fontFeatures: const [FontFeature.tabularFigures()],
                  letterSpacing: 2,
                ),
              ),
            ),
          ],
        );
      case _Phase.failed:
        content = Text(_failure ?? str.deviceApprovalUnavailable);
    }

    return AlertDialog(
      title: Text(str.deviceApprovalRequestButton),
      content: SizedBox(width: 420, child: content),
      actions: [
        if (failed)
          TextButton(
            onPressed: () => Navigator.of(context).pop<DeviceApprovalPayload>(null),
            child: Text(str.alertClose),
          )
        else
          TextButton(onPressed: _cancel, child: Text(str.alertCancel)),
      ],
    );
  }
}
