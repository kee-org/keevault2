import 'package:keevault/import/mapping/text_clean.dart';

/// A note in the `NoteType:` plus `Key:Value` layout used by LastPass secure notes and similar sources.
class NoteKv {
  /// The value after `NoteType:` on the first line, or null when the note has no such line.
  final String? noteType;

  /// `Key:Value` lines in source order. Keys and values are trimmed; empty values are kept for the caller to filter.
  /// `Language` and `NoteType` lines are not included.
  final List<MapEntry<String, String>> pairs;

  /// The remainder of the `Notes:` line and every following line, joined with `\n`. Empty when there is no
  /// `Notes:` line.
  final String notes;

  const NoteKv({this.noteType, this.pairs = const [], this.notes = ''});
}

const _notesPrefix = 'Notes:';
const _noteTypePrefix = 'NoteType:';
const _excludedKeys = {'Language', 'NoteType'};

/// Parses a note whose first line is `NoteType:<type>`. Any other note is returned whole as [NoteKv.notes], so the
/// caller can treat it as a plain note.
///
/// A line without a colon before `Notes:` continues the value of the previous pair (joined with `\n`), and is
/// ignored when there is no such pair. Values may contain `:`, so each line is split on its first colon only.
NoteKv parseNoteKv(String text) {
  final normalised = normaliseLineEndings(text);
  final lines = normalised.split('\n');
  final first = lines.first.trimLeft();
  if (!first.startsWith(_noteTypePrefix)) {
    return NoteKv(notes: normalised);
  }

  final noteType = first.substring(_noteTypePrefix.length).trim();
  // Pairs are held as mutable [key, value] so that continuation lines can extend the value.
  final pairs = <List<String>>[];
  // Whether the previous line was a kept pair (continuations of an excluded key are dropped).
  var previousKept = false;
  var notes = '';

  for (var i = 1; i < lines.length; i++) {
    final line = lines[i];
    if (line.startsWith(_notesPrefix)) {
      final tail = [line.substring(_notesPrefix.length).trimLeft(), ...lines.sublist(i + 1)];
      notes = tail.join('\n').trimRight();
      break;
    }

    final colon = line.indexOf(':');
    if (colon < 0) {
      if (previousKept) pairs.last[1] = '${pairs.last[1]}\n$line';
      continue;
    }

    final key = line.substring(0, colon).trim();
    if (_excludedKeys.contains(key)) {
      previousKept = false;
      continue;
    }
    pairs.add([key, line.substring(colon + 1)]);
    previousKept = true;
  }

  return NoteKv(noteType: noteType, pairs: [for (final p in pairs) MapEntry(p[0], p[1].trim())], notes: notes);
}
