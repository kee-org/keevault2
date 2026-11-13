import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/account_cubit.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';
import '../support/message_body.dart';
import '../vault_backend/messages_service.dart';
import '../vault_backend/user.dart';
import 'bottom.dart';
import 'centered_max_width.dart';
import 'coloured_safe_area_widget.dart';
import 'dialog_utils.dart';

/// Private messages to the Kee Vault support team (ported from Kee Vault 1).
class SupportMessagesWidget extends StatelessWidget {
  const SupportMessagesWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final lead = wideAppBarLeading(context);
    return ColouredSafeArea(
      child: Scaffold(
        appBar: AppBar(leading: lead.leading, leadingWidth: lead.leadingWidth, title: Text(str.supportMessagesTitle)),
        body: BlocBuilder<AccountCubit, AccountState>(
          builder: (context, state) {
            if (state is AccountAuthenticated && state is! AccountEmailNotVerified) {
              return SupportMessagesView(service: RepositoryProvider.of<MessagesService>(context), user: state.user);
            }
            return Padding(padding: const EdgeInsets.all(16.0), child: Text(S.of(context).settingsNotSignedInError));
          },
        ),
      ),
    );
  }
}

/// The support conversation for a signed in [user]: their details, the messages and a box to send a new one.
class SupportMessagesView extends StatefulWidget {
  const SupportMessagesView({super.key, required this.service, required this.user});

  final MessagesService service;
  final User user;

  @override
  State<SupportMessagesView> createState() => _SupportMessagesViewState();
}

String _nameOrAnonymous(String text) {
  final trimmed = text.trim();
  return trimmed.isEmpty ? 'Anonymous' : trimmed;
}

class _SupportMessagesViewState extends State<SupportMessagesView> {
  SupportConversation? _conversation;
  bool _loadFailed = false;
  bool _seeded = false;
  bool _saving = false;
  bool _sending = false;
  // Replies by email are on unless the saved details say otherwise (a new account has no saved details)
  bool _useEmail = true;

  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _newMessage = TextEditingController();

  @override
  void initState() {
    super.initState();
    _newMessage.addListener(_onFieldChanged);
    _firstName.addListener(_onFieldChanged);
    _lastName.addListener(_onFieldChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    _newMessage.removeListener(_onFieldChanged);
    _firstName.removeListener(_onFieldChanged);
    _lastName.removeListener(_onFieldChanged);
    _firstName.dispose();
    _lastName.dispose();
    _newMessage.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    setState(() {});
  }

  /// True when the name fields or the email checkbox differ from the saved details.
  bool _detailsChanged(SupportUser loaded) {
    return _nameOrAnonymous(_firstName.text) != loaded.firstname ||
        _nameOrAnonymous(_lastName.text) != loaded.lastname ||
        _useEmail != loaded.useEmail;
  }

  Future<void> _load() async {
    try {
      final conversation = await widget.service.list(widget.user);
      if (!mounted) return;
      setState(() {
        _conversation = conversation;
        _loadFailed = false;
        if (!_seeded) {
          // Only the first load fills the form, so a reload never overwrites what the user is typing.
          _seeded = true;
          _firstName.text = conversation.user?.firstname ?? '';
          _lastName.text = conversation.user?.lastname ?? '';
          _useEmail = conversation.user?.useEmail ?? true;
        }
      });
    } catch (e) {
      l.w('Support messages list failed: ${e.runtimeType}');
      if (!mounted) return;
      setState(() => _loadFailed = true);
    }
  }

  Future<void> _reloadAfterDelay() async {
    // The backend indexes new data asynchronously, so a reload straight away can miss the change
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    await _load();
  }

  Future<void> _saveDetails() async {
    final loaded = _conversation?.user;
    if (loaded == null || _saving) return;

    final changes = <String, dynamic>{};
    final firstName = _nameOrAnonymous(_firstName.text);
    final lastName = _nameOrAnonymous(_lastName.text);
    if (firstName != loaded.firstname) changes['firstname'] = firstName;
    if (lastName != loaded.lastname) changes['lastname'] = lastName;
    if (_useEmail != loaded.useEmail) changes['useEmail'] = _useEmail;
    if (changes.isEmpty) return;

    setState(() => _saving = true);
    var ok = false;
    try {
      ok = await widget.service.add(widget.user, changes: changes);
    } catch (e) {
      l.w('Support details save failed: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).supportDetailsSaved)));
      unawaited(_reloadAfterDelay());
    } else {
      await DialogUtils.showErrorDialog(context, null, S.of(context).supportCommsError);
    }
  }

  Future<void> _send() async {
    final text = _newMessage.text.trim();
    if (_sending || text.isEmpty) return;

    final isNewAccount = !(_conversation?.hasSupportAccount ?? false);
    setState(() => _sending = true);
    var ok = false;
    try {
      if (isNewAccount) {
        ok = await widget.service.create(
          widget.user,
          SupportUser(
            firstname: _nameOrAnonymous(_firstName.text),
            lastname: _nameOrAnonymous(_lastName.text),
            useEmail: _useEmail,
          ),
          text,
        );
      } else {
        ok = await widget.service.add(widget.user, body: text);
      }
    } catch (e) {
      l.w('Support message send failed: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) {
      await DialogUtils.showErrorDialog(context, null, S.of(context).supportCommsError);
      return;
    }

    _newMessage.clear();
    if (isNewAccount) {
      final str = S.of(context);
      // Only the title is shown: "Message sent" says all the user needs to know here
      await showDialog<void>(
        context: context,
        routeSettings: const RouteSettings(name: '/dialog/alert/supportMessageSent'),
        builder: (context) => AlertDialog(
          title: Text(str.supportAccountCreatedTitle),
          actions: [
            TextButton(
              child: Text(MaterialLocalizations.of(context).okButtonLabel),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
      // The new account takes a while to appear, so send the user back to where they came from
      if (!mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } else {
      unawaited(_reloadAfterDelay());
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final conversation = _conversation;

    if (_loadFailed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(str.supportLoadError, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async => await DialogUtils.openUrl('https://forum.kee.pm'),
                child: Text(str.visitTheForum),
              ),
              IconButton(
                icon: Icon(Icons.refresh),
                onPressed: () {
                  setState(() => _loadFailed = false);
                  unawaited(_load());
                },
              ),
            ],
          ),
        ),
      );
    }

    if (conversation == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final canSend = !_sending && _newMessage.text.trim().isNotEmpty;
    final loaded = conversation.user;
    final canSaveDetails = !_saving && loaded != null && _detailsChanged(loaded);

    final firstNameField = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: TextField(
        controller: _firstName,
        decoration: InputDecoration(labelText: str.supportFirstName),
      ),
    );
    final lastNameField = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: TextField(
        controller: _lastName,
        decoration: InputDecoration(labelText: str.supportLastName),
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: CenteredMaxWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(str.supportYourDetails, style: theme.textTheme.titleLarge),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth > 800) {
                  return Row(
                    children: [
                      Expanded(child: firstNameField),
                      const SizedBox(width: 16),
                      Expanded(child: lastNameField),
                    ],
                  );
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [firstNameField, lastNameField]);
              },
            ),
            CheckboxListTile(
              title: Text(str.supportEnableEmails, textAlign: TextAlign.end),
              value: _useEmail,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => setState(() => _useEmail = value ?? false),
            ),
            if (conversation.hasSupportAccount)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OutlinedButton(
                  onPressed: canSaveDetails ? () async => await _saveDetails() : null,
                  child: Text(str.supportSaveDetails),
                ),
              ),
            const SizedBox(height: 24),
            Text(str.supportMessages, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(str.supportMessagesExplainer),
            const SizedBox(height: 8),
            if (conversation.messages.isEmpty)
              Text(str.supportNoMessagesYet)
            else
              for (final message in conversation.messages)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: _MessageCard(message: message),
                ),
            const SizedBox(height: 16),
            TextField(
              controller: _newMessage,
              minLines: 4,
              maxLines: 12,
              keyboardType: TextInputType.multiline,
              inputFormatters: [LengthLimitingTextInputFormatter(MessagesService.maxMessageLength)],
              decoration: InputDecoration(labelText: str.supportNewMessage, border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                onPressed: canSend ? () async => await _send() : null,
                child: _sending
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(str.supportSendMessage),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The time of a message as a local [DateTime], or null when it is in neither form we understand. The backend sends
/// either a number since the epoch (seconds, or milliseconds for large values) or an ISO 8601 string.
DateTime? _parseMessageTime(String at) {
  final trimmed = at.trim();
  final number = num.tryParse(trimmed);
  if (number != null) {
    // 1e11 seconds is in the year 5138, so anything smaller than that is seconds and anything larger is milliseconds
    final millis = number.abs() < 1e11 ? (number * 1000).round() : number.round();
    return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toLocal();
  }
  return DateTime.tryParse(trimmed)?.toLocal();
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message});

  final SupportMessage message;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final loc = MaterialLocalizations.of(context);
    final parsed = _parseMessageTime(message.at);
    final when = parsed == null
        ? message.at
        : '${loc.formatMediumDate(parsed)} ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(parsed))}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message.isFromMe ? str.supportSenderMe : str.supportSenderTeam, style: theme.textTheme.titleSmall),
            Text(when, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            _MessageBodyText(body: message.body),
          ],
        ),
      ),
    );
  }
}

/// Shows a message body as plain text with tappable links. Owns the gesture recognisers for its links.
class _MessageBodyText extends StatefulWidget {
  const _MessageBodyText({required this.body});

  final String body;

  @override
  State<_MessageBodyText> createState() => _MessageBodyTextState();
}

class _MessageBodyTextState extends State<_MessageBodyText> {
  late FormattedMessageBody _formatted;

  /// One entry per segment of [_formatted]: a recogniser for each link, null for plain text.
  List<TapGestureRecognizer?> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(covariant _MessageBodyText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body != widget.body) {
      _disposeRecognizers();
      _parse();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _parse() {
    _formatted = FormattedMessageBody.parse(widget.body);
    _recognizers = [
      for (final segment in _formatted.segments)
        if (segment is LinkSegment)
          TapGestureRecognizer()
            ..onTap = () {
              unawaited(DialogUtils.openUrl(segment.uri.toString()));
            }
        else
          null,
    ];
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer?.dispose();
    }
    _recognizers = [];
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);

    if (_formatted.unavailable) {
      return Text(
        str.supportMessageUnavailable,
        style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
      );
    }

    final bodyStyle = theme.textTheme.bodyMedium;
    final linkStyle = bodyStyle?.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: theme.colorScheme.primary,
    );
    final segments = _formatted.segments;
    return SelectableText.rich(
      TextSpan(
        style: bodyStyle,
        children: [
          for (var i = 0; i < segments.length; i++)
            TextSpan(
              text: segments[i].text,
              style: segments[i] is LinkSegment ? linkStyle : null,
              recognizer: _recognizers[i],
            ),
        ],
      ),
    );
  }
}
