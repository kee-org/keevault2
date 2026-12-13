import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/widgets/editable_list.dart';

import '../generated/l10n.dart';

class IntegrationSettingsWidget extends StatefulWidget {
  const IntegrationSettingsWidget({super.key});

  @override
  State<IntegrationSettingsWidget> createState() => _IntegrationSettingsWidgetState();
}

class _IntegrationSettingsWidgetState extends State<IntegrationSettingsWidget> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<EntryCubit, EntryState>(
      builder: (context, state) {
        final entry = (state as EntryLoaded).entry;
        return Padding(
          padding: const EdgeInsets.all(16.0),
          child: ExpansionPanelList(
            expansionCallback: (int index, bool isExpanded) {
              setState(() {
                _isExpanded = !_isExpanded;
              });
            },
            children: [
              ExpansionPanel(
                canTapOnHeader: true,
                isExpanded: _isExpanded,
                headerBuilder: (context, isExpanded) => ListTile(title: Text(str.integrationSettings)),
                body: Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 0, 16.0, 16.0),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: Text(str.integrationSettingsExplainer),
                      ),
                      Divider(indent: 16, endIndent: 16),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ListTile(
                              title: Text(str.showEntryInBrowsersAndApps),
                              leading: Switch(
                                value: !entry.browserSettings.matcherConfigs.any(
                                  (mc) => mc.matcherType == EntryMatcherType.Hide,
                                ),
                                onChanged: (bool? show) {
                                  if (show != null) {
                                    final cubit = BlocProvider.of<EntryCubit>(context);
                                    final newList = entry.browserSettings.matcherConfigs
                                        .where((mc) => mc.matcherType != EntryMatcherType.Hide)
                                        .toList();
                                    if (!show) {
                                      newList.add(EntryMatcherConfig(matcherType: EntryMatcherType.Hide));
                                    }
                                    final newSettings = entry.browserSettings.copyWith(matcherConfigs: newList);
                                    cubit.update(browserSettings: newSettings);
                                  }
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (PlatformCapabilities.current.supportsKeeBrowserExtension) ...[
                        Divider(indent: 16, endIndent: 16),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: BrowserBehaviourWidget(
                                behaviour: entry.browserSettings.behaviour ?? BrowserAutoFillBehaviour.Default,
                              ),
                            ),
                          ],
                        ),
                      ],
                      Divider(indent: 16, endIndent: 16),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: EditableListWidget<String>(
                              hint: str.entryIntegrationHintNewUrl,
                              title: str.additionalUrlsToMatch,
                              items: entry.browserSettings.includeUrls
                                  .whereType<String>()
                                  .cast<String>()
                                  .map((s) => s.toLowerCase())
                                  .toList(growable: false),
                              onAddFromString: (String value) {
                                final cubit = BlocProvider.of<EntryCubit>(context);
                                cubit.update(
                                  browserSettings: entry.browserSettings.copyWith(
                                    includeUrls: [...entry.browserSettings.includeUrls, value],
                                  ),
                                );
                                return true;
                              },
                              onRemove: (String value) {
                                final cubit = BlocProvider.of<EntryCubit>(context);
                                cubit.update(
                                  browserSettings: entry.browserSettings.copyWith(
                                    includeUrls: entry.browserSettings.includeUrls
                                        .where((url) => url is! String || url != value)
                                        .toList(),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                      Divider(indent: 16, endIndent: 16),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: MatchAccuracyRadioWidget(
                              minimumMatchAccuracy:
                                  entry.browserSettings.matcherConfigs
                                      .firstWhereOrNull((mc) => mc.matcherType == EntryMatcherType.Url)
                                      ?.urlMatchMethod ??
                                  MatchAccuracy.Domain,
                            ),
                          ),
                        ],
                      ),
                      Divider(indent: 16, endIndent: 16),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: EditableListWidget<String>(
                              hint: str.entryIntegrationHintNewId,
                              title: str.androidAppIdsToMatch,
                              items: entry.androidPackageNames.map((s) => s.toLowerCase()).toList(growable: false),
                              onAddFromString: (String value) {
                                final cubit = BlocProvider.of<EntryCubit>(context);
                                cubit.update(androidPackageNames: [...entry.androidPackageNames, value]);
                                return true;
                              },
                              onRemove: (String value) {
                                final cubit = BlocProvider.of<EntryCubit>(context);
                                cubit.update(
                                  androidPackageNames: entry.androidPackageNames.where((i) => i != value).toList(),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Labels for the Kee browser extension's autofill and autosubmit behaviours of an entry, in display order.
List<(BrowserAutoFillBehaviour, String)> browserBehaviourLabels(S str) => [
  (BrowserAutoFillBehaviour.Default, str.behaviourDefault),
  (BrowserAutoFillBehaviour.AlwaysAutoFillAlwaysAutoSubmit, str.behaviourAutofillAndAutosubmit),
  (BrowserAutoFillBehaviour.AlwaysAutoFill, str.behaviourAlwaysAutofill),
  (BrowserAutoFillBehaviour.AlwaysAutoFillNeverAutoSubmit, str.behaviourAutofillNeverAutosubmit),
  (BrowserAutoFillBehaviour.NeverAutoSubmit, str.behaviourNeverAutosubmit),
  (BrowserAutoFillBehaviour.NeverAutoFillNeverAutoSubmit, str.behaviourNeverAutofill),
];

class BrowserBehaviourWidget extends StatelessWidget {
  final BrowserAutoFillBehaviour behaviour;
  const BrowserBehaviourWidget({super.key, required this.behaviour});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(str.browserExtensionBehaviour, style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        DropdownMenu<BrowserAutoFillBehaviour>(
          // Keyed by the value so that an outside change (such as discarding edits) shows up.
          key: ValueKey(behaviour),
          label: Text(str.overrideBehaviour),
          initialSelection: behaviour,
          requestFocusOnTap: false,
          dropdownMenuEntries: [
            for (final (value, label) in browserBehaviourLabels(str)) DropdownMenuEntry(value: value, label: label),
          ],
          onSelected: (value) {
            if (value == null || value == behaviour) return;
            final cubit = BlocProvider.of<EntryCubit>(context);
            final entry = (cubit.state as EntryLoaded).entry;
            cubit.update(browserSettings: entry.browserSettings.copyWith(behaviour: value));
          },
        ),
      ],
    );
  }
}

class MatchAccuracyRadioWidget extends StatefulWidget {
  final MatchAccuracy minimumMatchAccuracy;
  const MatchAccuracyRadioWidget({super.key, required this.minimumMatchAccuracy});

  @override
  State<MatchAccuracyRadioWidget> createState() => _MatchAccuracyRadioWidgetState();
}

class _MatchAccuracyRadioWidgetState extends State<MatchAccuracyRadioWidget> with SingleTickerProviderStateMixin {
  void onChanged(MatchAccuracy? value) {
    if (value != null) {
      final cubit = BlocProvider.of<EntryCubit>(context);
      final entry = (cubit.state as EntryLoaded).entry;
      final newList = entry.browserSettings.matcherConfigs
          .where((mc) => mc.matcherType != EntryMatcherType.Url)
          .toList();
      newList.add(EntryMatcherConfig.forDefaultUrlMatchBehaviour(value));
      final newSettings = entry.browserSettings.copyWith(matcherConfigs: newList);
      cubit.update(browserSettings: newSettings);
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(str.minURLMatchAccuracy, style: theme.textTheme.titleMedium),
        Tooltip(
          message: str.minimumMatchAccuracyDomainExplainer,
          child: RadioListTile<MatchAccuracy>(
            title: Text(str.domain),
            value: MatchAccuracy.Domain,
            groupValue: widget.minimumMatchAccuracy,
            onChanged: onChanged,
          ),
        ),
        Tooltip(
          message: str.minimumMatchAccuracyHostnameExplainer,
          child: RadioListTile<MatchAccuracy>(
            title: Text(str.hostname),
            value: MatchAccuracy.Hostname,
            groupValue: widget.minimumMatchAccuracy,
            onChanged: onChanged,
          ),
        ),
        Tooltip(
          message: str.minimumMatchAccuracyExactExplainer,
          child: RadioListTile<MatchAccuracy>(
            title: Text(str.exact),
            value: MatchAccuracy.Exact,
            groupValue: widget.minimumMatchAccuracy,
            onChanged: onChanged,
          ),
        ),
        AnimatedSize(
          duration: Duration(milliseconds: 750),
          child: SizedBox(
            height: widget.minimumMatchAccuracy == MatchAccuracy.Exact ? null : 0.0,
            child: Text(str.minURLMatchAccuracyExactWarning),
          ),
        ),
      ],
    );
  }
}
