import 'dart:math';

// The Flutter widgets library is the only one that exports the `characters` extension (`.characters`), which splits a
// profile's include text into user-perceived characters.
import 'package:flutter/widgets.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/phonetic.dart';

/// Generates one password from [profile] with the app's own generator. The password generator screen and the browser
/// extension's `GeneratePassword` both use it. The result is a secret: never log it.
///
/// Returns an empty string when the profile has no characters to choose from.
String generatePasswordForProfile(PasswordGeneratorProfile profile) {
  if (profile.name == 'Pronounceable') {
    return _generatePronounceable(profile.length);
  } else if (profile.name == 'Mac') {
    return _generateMac();
  }
  // Users may supply grapheme clusters that comprise of multiple runes. The expectation would
  //  be that each of these counts as 1 towards the desired length, and we must also beware of splitting
  // them into constituent runes and shuffling the result since this is likely to result in unprintable
  // and likely illogical user-perceived characters.
  // Because direct index access to the stream of grapheme clusters ("Characters")
  //  is not possible, we instead iterate through the list of candidates once and
  // then directly access the desired characters. Maybe we could find a way to populate
  // the relevant positions in the final password array when we first iterate to a selected
  //  position index which will make generating very long passwords a touch more efficient
  // but it probably won't be noticeable above the costs for random number generation anyway.

  final candidateCharacterSets = StringBuffer(profile.include);
  if (profile.ambiguous) candidateCharacterSets.write(PasswordGeneratorCharRanges.ambiguous);
  if (profile.brackets) candidateCharacterSets.write(PasswordGeneratorCharRanges.brackets);
  if (profile.digits) candidateCharacterSets.write(PasswordGeneratorCharRanges.digits);
  if (profile.lower) candidateCharacterSets.write(PasswordGeneratorCharRanges.lower);
  if (profile.upper) candidateCharacterSets.write(PasswordGeneratorCharRanges.upper);
  if (profile.high) candidateCharacterSets.write(PasswordGeneratorCharRanges.high);
  if (profile.special) candidateCharacterSets.write(PasswordGeneratorCharRanges.special);

  final candidateCharacters = candidateCharacterSets.toString().characters.toList(growable: false);
  if (candidateCharacters.isEmpty) {
    return '';
  }

  final selectedCharacters = <String>[];
  final randomness = passwordRandomness();

  for (var i = 0; i < profile.length; i++) {
    selectedCharacters.add(candidateCharacters[randomness.nextInt(candidateCharacters.length)]);
  }

  return selectedCharacters.join('');
}

/// Where generated passwords get their randomness. Only tests replace it (the marketing renderer uses a fixed seed, so
/// its screenshots show the same password every time).
@visibleForTesting
Random Function() passwordRandomness = Random.secure;

String _generateMac() {
  final randomness = passwordRandomness();
  final output = <String>[];
  for (var i = 0; i < 6; i++) {
    output.add(randomness.nextInt(255).toRadixString(16).padLeft(2, '0'));
  }
  return output.join(':');
}

String _generatePronounceable(int length) {
  //TODO:f: Split large strings into multiple "words" of random lengths between around 6 and 12 characters
  // final wordLengths = [];
  // int assignedLength = 0;
  // do {
  //   final nextLength = 6 + Random().nextInt(5);

  // } while (assignedLength < length - 6);
  return generate(
    Options(length: length, compoundSimplicity: 3, phoneticSimplicity: 3, randomSource: passwordRandomness()),
  );
}
