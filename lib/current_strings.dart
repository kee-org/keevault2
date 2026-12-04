import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';
import 'package:keevault/generated/l10n.dart';

/// The localised strings for the locale the app is currently using, for code that has no [BuildContext] (cubits, the
/// quick unlocker, ...). Widgets should keep using `S.of(context)`.
///
/// This replaces `S.current` and `S.load`, which the Flutter Intl plugin's generator provided but `flutter gen-l10n`
/// (which now generates `lib/generated/l10n.dart`) does not.
class CurrentStrings {
  CurrentStrings._();

  /// Use this in place of `S.delegate` in `localizationsDelegates` so that [current] follows the app's locale.
  static const LocalizationsDelegate<S> delegate = _CurrentStringsDelegate();

  // English is the only locale and the template, so there is always something sensible to use before the first load.
  static S _current = lookupS(const Locale('en'));

  static S get current => _current;

  /// Loads the strings for [locale] and makes them the [current] ones.
  ///
  /// This must stay synchronous (a [SynchronousFuture], as Flutter's own delegates return). A `Localizations` widget
  /// whose delegates do not all load synchronously builds nothing until they finish, so every new one (the material_ui
  /// compatibility bridge makes one each time it is inserted into the tree) would drop its subtree for a frame. With the
  /// app's `Navigator` in that subtree, the navigator was recreated and the app went back to its start screen, which
  /// shows a spinner for ever when the vault is already open.
  static Future<S> load(Locale locale) {
    final strings = lookupS(locale);
    _current = strings;
    return SynchronousFuture<S>(strings);
  }
}

class _CurrentStringsDelegate extends LocalizationsDelegate<S> {
  const _CurrentStringsDelegate();

  @override
  bool isSupported(Locale locale) => S.delegate.isSupported(locale);

  @override
  Future<S> load(Locale locale) => CurrentStrings.load(locale);

  @override
  bool shouldReload(_CurrentStringsDelegate old) => false;
}
