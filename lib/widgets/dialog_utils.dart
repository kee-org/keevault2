import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:keevault/logging/logger.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app.dart';
import '../config/routes.dart';
import '../extension_methods.dart';

import 'package:keevault/generated/l10n.dart';

class DialogUtils {
  static Future<dynamic> showSimpleAlertDialog(
    BuildContext context,
    String? title,
    String content, {
    List<Widget>? moreActions,
    String routeName = '/dialog/alert/',
    required String routeAppend,
  }) {
    final materialLoc = MaterialLocalizations.of(context);
    return showDialog<dynamic>(
      context: context,
      routeSettings: RouteSettings(name: routeName + routeAppend),
      builder: (context) {
        return AlertDialog(
          scrollable: true,
          title: title == null ? null : Text(title),
          content: Text(content),
          actions: <Widget>[
            ...?moreActions,
            TextButton(
              child: Text(materialLoc.okButtonLabel),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  static Future<dynamic> showErrorDialog(
    BuildContext context,
    String? title,
    String content, {
    String? routeAppend,
  }) async {
    final materialLoc = MaterialLocalizations.of(context);
    return showDialog<dynamic>(
      context: context,
      routeSettings: RouteSettings(name: '/dialog/alert/error${routeAppend?.prepend('/') ?? ''}'),
      builder: (context) {
        return AlertDialog(
          scrollable: true,
          title: title == null ? null : Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [Flexible(child: Center(child: Text(content)))],
            ),
          ),
          actions: <Widget>[
            TextButton(
              child: Text(S.of(context).openLogConsole),
              onPressed: () async {
                Navigator.of(context).pop();
                await AppConfig.router.navigateTo(AppConfig.navigatorKey.currentContext!, Routes.logger);
              },
            ),
            TextButton(
              child: Text(materialLoc.okButtonLabel),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  static Future<bool> openUrl(String url) async {
    var result = false;
    try {
      result = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on PlatformException {
      result = false;
    }
    if (!result) {
      final context = AppConfig.navigatorKey.currentContext;
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(S.of(context).urlOpenFailed), duration: Duration(seconds: 4)));
      }
    }
    return result;
  }

  static Future<bool> showConfirmDialog({required BuildContext context, required ConfirmDialogParams params}) async {
    return (await showDialog<bool>(
          context: context,
          routeSettings: const RouteSettings(name: '/dialog/confirm'),
          builder: (context) => ConfirmDialog(params: params),
        )) ==
        true;
  }

  static Future<bool?> showIgnorableConfirmDialog({
    required BuildContext context,
    required ConfirmDialogParams params,
  }) async {
    return (await showDialog<bool>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/ignorableConfirm'),
      builder: (context) => ConfirmDialog(params: params),
    ));
  }
}

class ConfirmDialogParams {
  ConfirmDialogParams({
    this.title,
    required this.content,
    this.details,
    this.positiveButtonText = 'OK',
    this.negativeButtonText = 'CANCEL',
  });

  final String? title;
  final String content;

  /// Shown below [content]
  final Widget? details;
  final String positiveButtonText;
  final String negativeButtonText;
}

class ConfirmDialog extends StatelessWidget with DialogMixin<bool> {
  const ConfirmDialog({super.key, required this.params});
  final ConfirmDialogParams params;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: params.title != null ? Text(params.title!) : null,
      content: params.details == null
          ? Text(params.content)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(params.content), const SizedBox(height: 12), params.details!],
            ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(params.negativeButtonText)),
        TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(params.positiveButtonText)),
      ],
    );
  }

  @override
  String get name => '/dialog/confirm';
}

mixin DialogMixin<T> on Widget {
  String get name;

  Future<T?> show(BuildContext context) => showDialog<T>(
    context: context,
    routeSettings: RouteSettings(name: name),
    builder: (context) => this,
  );
}

/// An additional button for [SimplePromptDialog] that can produce the answer without the user typing it. If [run]
/// returns a value the dialog closes with it, otherwise the dialog stays open.
class PromptAction {
  const PromptAction({required this.label, required this.icon, required this.run});
  final String label;
  final IconData icon;
  final Future<String?> Function() run;
}

class SimplePromptDialog extends StatefulWidget with DialogMixin<String> {
  const SimplePromptDialog({
    super.key,
    this.title,
    this.labelText,
    this.initialValue = '',
    this.helperText,
    this.bodyText,
    this.icon,
    this.extraActions = const [],
    this.validator,
  });
  final List<PromptAction> extraActions;

  /// Returns an error message to show (and block OK) for the current text, or null when it is acceptable.
  final String? Function(String value)? validator;
  final String? title;
  final String? labelText;
  final String? helperText;
  final String? initialValue;
  final String? bodyText;
  final Widget? icon;

  @override
  State<SimplePromptDialog> createState() => _SimplePromptDialogState();

  @override
  String get name => '/dialog/prompt/simple';
}

class _SimplePromptDialogState extends State<SimplePromptDialog> with WidgetsBindingObserver {
  late TextEditingController _controller;
  AppLifecycleState? _previousState;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    l.d('lifecycle state changed to $state (was: $_previousState)');
    _previousState = state;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final str = S.of(context);
    return AlertDialog(
      scrollable: true,
      title: widget.title == null ? null : Text(widget.title!),
      content: Container(
        constraints: const BoxConstraints(minWidth: 400.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Visibility(
              visible: widget.bodyText?.isNotEmpty ?? false,
              child: Flexible(child: Text(widget.bodyText ?? '', style: theme.textTheme.bodyMedium)),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 24.0),
              child: TextField(
                controller: _controller,
                decoration: InputDecoration(
                  border: OutlineInputBorder(),
                  prefixIcon: widget.icon,
                  labelText: widget.labelText,
                  helperText: widget.helperText ?? '',
                  helperMaxLines: 1,
                  errorText: _error,
                  errorMaxLines: 2,
                ),
                onChanged: widget.validator == null
                    ? null
                    : (value) => setState(() => _error = widget.validator!(value)),
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                maxLines: 1,
                onEditingComplete: () {
                  if (_error == null) Navigator.of(context).pop(_controller.text);
                },
              ),
            ),
            if (widget.extraActions.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final action in widget.extraActions)
                      OutlinedButton.icon(
                        icon: Icon(action.icon),
                        label: Text(action.label),
                        onPressed: () async {
                          final navigator = Navigator.of(context);
                          final answer = await action.run();
                          if (answer != null) navigator.pop(answer);
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      contentPadding: EdgeInsets.fromLTRB(24, 24, 24, 0),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(str.alertCancel.toUpperCase()),
        ),
        TextButton(
          onPressed: _error != null
              ? null
              : () {
                  Navigator.of(context).pop(_controller.text);
                },
          child: Text(str.alertOk.toUpperCase()),
        ),
      ],
    );
  }
}
