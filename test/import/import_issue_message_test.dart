import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/widgets/import/import_sources.dart';

void main() {
  setUpAll(() async {
    await CurrentStrings.load(const Locale('en'));
  });

  test('an SSH key that could not be converted has its own message, which names the entry field', () {
    final s = CurrentStrings.current;
    const issue = ImportIssue(ImportIssueCodes.sshKeyNotConverted, detail: 'item 9');

    expect(
      importIssueMessage(s, issue),
      "An SSH key could not be converted for use with SSH agents; it is kept in the entry's fields.",
    );
    expect(importIssueMessage(s, issue), isNot(s.importIssueOther));
  });

  test('a code with no message of its own gets the generic sentence', () {
    final s = CurrentStrings.current;
    expect(importIssueMessage(s, const ImportIssue('someFutureCode')), s.importIssueOther);
  });
}
