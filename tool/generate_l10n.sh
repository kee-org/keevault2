#!/usr/bin/env bash
# Regenerates lib/generated (the S class and the message catalogues) from lib/l10n/intl_en.arb with the intl_utils package, the
# same generator as the Flutter Intl IDE plugin, and then makes the one change its output needs on Flutter 3.50 and later:
# it imports package:flutter/material.dart, which Flutter has deprecated, although it only uses what package:flutter/widgets.dart
# has (Locale, BuildContext, Localizations, LocalizationsDelegate). test/generated_l10n_test.dart fails if the import returns.
#
#   tool/generate_l10n.sh
#   DART=$HOME/fvm/versions/<version of .fvmrc>/bin/cache/dart-sdk/bin/dart tool/generate_l10n.sh   # inside a read-only sandbox
#
# One-off: dart pub global activate intl_utils
set -euo pipefail
cd "$(dirname "$0")/.."
DART="${DART:-dart}"
$DART pub global run intl_utils:generate
sed -i "s#^import 'package:flutter/material.dart';#import 'package:flutter/widgets.dart';#" lib/generated/l10n.dart
