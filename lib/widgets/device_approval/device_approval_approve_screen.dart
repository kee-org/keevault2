import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/device_approval/device_approval_approver.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';
import 'package:keevault/device_approval/device_approval_relays.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/vault_backend/user.dart';

/// The phone side of "Approve from your phone": lists the other devices that are asking to sign in to this account,
/// and, for the one the user picks, takes the 6 digits shown on that device and sends the vault credentials to it.
///
/// Used from the settings screen, with the vault open. The phone never shows the code: the user types what the other
/// device shows.
class DeviceApprovalApproveScreen extends StatefulWidget {
  const DeviceApprovalApproveScreen({super.key, this.user, this.pollInterval = const Duration(seconds: 2)});

  /// The signed-in account. When null, the current account from [AccountCubit] is used.
  final User? user;

  /// How often the relay is polled while waiting for the code to appear. Tests shorten it.
  final Duration pollInterval;

  @override
  State<DeviceApprovalApproveScreen> createState() => _DeviceApprovalApproveScreenState();
}

class _DeviceApprovalApproveScreenState extends State<DeviceApprovalApproveScreen> {
  late final DeviceApprovalApprover _approver;
  late final User? _user;

  /// Null while the list loads.
  List<PendingApprovalView>? _requests;

  /// Why the list could not be loaded, if it could not.
  String? _listError;

  /// A message about the last thing that happened (approved, or why a request ended), shown above the list.
  String? _notice;

  /// The request taken with [_accept], and its handshake. Both null while the list is showing.
  PendingApprovalView? _current;
  ApprovalHandshake? _handshake;

  /// Whether the other device has revealed its key, so the code can be typed.
  bool _codeReady = false;
  String? _codeError;
  int _wrongAttempts = 0;
  bool _busy = false;

  final _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _approver = DeviceApprovalApprover(DeviceApprovalRelays.instance, pollInterval: widget.pollInterval);
    _user = widget.user ?? BlocProvider.of<AccountCubit>(context).currentUserIfIdKnown;
    unawaited(_loadRequests());
  }

  @override
  void dispose() {
    // Leaving while waiting for the code refuses the request, so the other device does not wait for nothing.
    final handshake = _handshake;
    if (handshake != null) {
      unawaited(handshake.deny().catchError((Object _) {}));
    }
    _codeController.dispose();
    super.dispose();
  }

  String? get _token {
    final token = _user?.tokens?.identity;
    return (token == null || token.isEmpty) ? null : token;
  }

  Future<void> _loadRequests() async {
    final token = _token;
    if (token == null) {
      setState(() {
        _requests = const [];
        _listError = null;
      });
      return;
    }
    setState(() {
      _requests = null;
      _listError = null;
    });
    try {
      final requests = await _approver.pending(token);
      if (!mounted) return;
      setState(() => _requests = requests);
    } on DeviceApprovalException catch (e) {
      if (!mounted) return;
      setState(() {
        _requests = const [];
        _listError = _messageFor(S.of(context), e.code) ?? S.of(context).deviceApprovalUnavailable;
      });
    }
  }

  /// The text for a request that ended with [code], or null when there is nothing to say.
  String? _messageFor(S str, String code) {
    switch (code) {
      case 'denied':
      case 'commitment-mismatch':
        return str.deviceApprovalFailed;
      case 'expired':
        return str.deviceApprovalExpired;
      case 'cancelled':
        return null;
      default:
        return str.deviceApprovalUnavailable;
    }
  }

  Future<void> _accept(PendingApprovalView request) async {
    final token = _token;
    if (token == null || _busy) return;
    final str = S.of(context);
    setState(() {
      _busy = true;
      _notice = null;
    });
    final ApprovalHandshake handshake;
    try {
      handshake = await _approver.accept(accessToken: token, request: request);
    } on DeviceApprovalException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = _messageFor(str, e.code);
      });
      unawaited(_loadRequests());
      return;
    }
    if (!mounted) {
      unawaited(handshake.deny().catchError((Object _) {}));
      return;
    }
    setState(() {
      _busy = false;
      _current = request;
      _handshake = handshake;
      _codeReady = false;
      _codeError = null;
      _wrongAttempts = 0;
      _codeController.clear();
    });
    unawaited(
      handshake.code.then(
        (_) {
          if (!mounted || !identical(_handshake, handshake)) return;
          setState(() => _codeReady = true);
        },
        onError: (Object error) {
          if (!mounted || !identical(_handshake, handshake)) return;
          final code = error is DeviceApprovalException ? error.code : 'error';
          _leaveRequest(_messageFor(str, code));
        },
      ),
    );
  }

  /// Back to the list, with [notice] above it (if any), and the list reloaded.
  void _leaveRequest(String? notice) {
    setState(() {
      _current = null;
      _handshake = null;
      _codeReady = false;
      _codeError = null;
      _busy = false;
      _notice = notice;
    });
    unawaited(_loadRequests());
  }

  Future<void> _approve() async {
    final handshake = _handshake;
    final vault = BlocProvider.of<VaultCubit>(context);
    final user = _user;
    if (handshake == null || user == null) return;
    final str = S.of(context);
    final typed = _codeController.text;
    if (typed.length != 6) {
      setState(() => _codeError = str.deviceApprovalWrongCode);
      return;
    }
    setState(() {
      _busy = true;
      _codeError = null;
    });
    final payload = await vault.deviceApprovalPayload(user);
    if (!mounted || !identical(_handshake, handshake)) return;
    if (payload == null) {
      setState(() {
        _busy = false;
        _codeError = str.deviceApprovalNoVault;
      });
      return;
    }
    try {
      await handshake.confirm(typedCode: typed, payload: payload);
    } on DeviceApprovalException catch (e) {
      if (!mounted || !identical(_handshake, handshake)) return;
      if (e.code == 'code-mismatch') {
        _wrongAttempts++;
        if (_wrongAttempts >= ApprovalHandshake.maxCodeAttempts) {
          // The handshake has denied the request after the last wrong code.
          _leaveRequest(str.deviceApprovalWrongCode);
        } else {
          setState(() {
            _busy = false;
            _codeError = str.deviceApprovalWrongCode;
            _codeController.clear();
          });
        }
        return;
      }
      _leaveRequest(_messageFor(str, e.code));
      return;
    }
    if (!mounted) return;
    _leaveRequest(str.deviceApprovalApproved);
  }

  Future<void> _deny() async {
    final handshake = _handshake;
    if (handshake == null) return;
    setState(() => _busy = true);
    try {
      await handshake.deny();
    } on DeviceApprovalException {
      // The request ends on its own if the deny fails.
    }
    if (!mounted) return;
    _leaveRequest(null);
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final current = _current;
    return Scaffold(
      appBar: AppBar(title: Text(str.deviceApprovalApproveTitle)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: current == null ? _buildList(str) : _buildCodeStep(str, current),
        ),
      ),
    );
  }

  Widget _buildList(S str) {
    final requests = _requests;
    return ListView(
      children: [
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(_notice!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          ),
        if (requests == null)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_listError != null)
          Text(_listError!)
        else if (requests.isEmpty)
          Text(str.deviceApprovalNoRequests)
        else
          for (final request in requests)
            ListTile(
              leading: const Icon(Icons.devices),
              title: Text(request.deviceDescription),
              subtitle: Text(
                MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(request.createdAt.toLocal())),
              ),
              enabled: !_busy,
              onTap: () => _accept(request),
            ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _busy ? null : _loadRequests,
          icon: const Icon(Icons.refresh),
          label: Text(str.deviceApprovalRefresh),
        ),
      ],
    );
  }

  Widget _buildCodeStep(S str, PendingApprovalView request) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        Text(request.deviceDescription, style: theme.textTheme.titleMedium),
        const SizedBox(height: 24),
        if (!_codeReady) ...[
          Text(str.deviceApprovalWaitingForCode),
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
        ] else ...[
          TextField(
            controller: _codeController,
            autofocus: true,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            decoration: InputDecoration(labelText: str.deviceApprovalEnterCode, border: const OutlineInputBorder()),
            onChanged: (_) => setState(() => _codeError = null),
            onSubmitted: (_) => _approve(),
          ),
          if (_codeError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_codeError!, style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _busy ? null : _approve, child: Text(str.deviceApprovalApprove)),
        ],
        const SizedBox(height: 8),
        TextButton(onPressed: _busy ? null : _deny, child: Text(str.deviceApprovalDeny)),
      ],
    );
  }
}
