import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:kdbx/kdbx.dart';

import 'event_loop_yield.dart';

/// What the vault is busy with
enum VaultWorkKind { opening, saving, merging, importing }

@immutable
class VaultWorkProgress {
  const VaultWorkProgress(this.kind, this.fraction);

  final VaultWorkKind kind;

  /// From 0 to 1
  final double fraction;

  int get percent => (fraction * 100).floor();
}

/// Opening and saving a vault in slices of work, so that the UI keeps drawing and reacting to input, and the progress
/// of the one under way for the UI to show.
///
/// kdbx.dart reads and saves through [progressFor] (set as the `defaultProgress` of every `KdbxFormat` the app makes,
/// see [configureKdbxFormat]): it works for about [slice] at a time and then lets the event loop run.
abstract final class VaultWork {
  /// The vault operation under way and how far it has got, or null when there is none
  static final ValueNotifier<VaultWorkProgress?> progress = ValueNotifier(null);

  /// Whether vault operations work in slices. Tests turn it off (test/flutter_test_config.dart): in the fake time of a
  /// widget test a pause would only end when the test pumps.
  static bool slicing = true;

  /// How long a slice of work lasts: short enough for the UI to draw between slices at close to its frame rate
  static Duration slice = const Duration(milliseconds: 12);

  /// Waits until the UI has drawn the state that says what the app is about to do (saving, for example), so that it
  /// shows at once rather than when the work first pauses. Tests turn it off, with [slicing].
  static Future<void> Function() showBusyState = _waitForFrame;

  static Object? _owner;

  /// A [KdbxProgress] that reports to [progress] and works in slices (unless [slicing] is off)
  static KdbxProgress progressFor(KdbxOperation operation) {
    final token = Object();
    final kind = switch (operation) {
      KdbxOperation.read => VaultWorkKind.opening,
      KdbxOperation.save => VaultWorkKind.saving,
      KdbxOperation.merge => VaultWorkKind.merging,
      KdbxOperation.import => VaultWorkKind.importing,
    };
    return KdbxProgress(
      yields: slicing,
      slice: slice,
      yieldToEventLoop: yieldToEventLoop,
      onProgress: (fraction) {
        // The operation that started last is the one shown
        if (fraction == 0 || _owner == null) {
          _owner = token;
        }
        if (identical(_owner, token)) {
          progress.value = VaultWorkProgress(kind, fraction);
        }
      },
      onDone: () {
        // Another operation may have started meanwhile (a server copy read during a save, for example): it now owns it
        if (identical(_owner, token)) {
          _owner = null;
          progress.value = null;
        }
      },
    );
  }

  /// Makes [format] work in slices and report its progress, and do its byte work with [bodyTransformer]
  static KdbxFormat configureKdbxFormat(KdbxFormat format, KdbxBodyTransformer bodyTransformer) {
    return format
      ..bodyTransformer = bodyTransformer
      ..defaultProgress = progressFor;
  }

  static Future<void> _waitForFrame() async {
    final binding = SchedulerBinding.instance;
    // Never waits long: with the app hidden, frames are not drawn at all
    await binding.endOfFrame.timeout(const Duration(milliseconds: 100), onTimeout: () {});
  }
}
