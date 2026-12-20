import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// BUT-2581: Firestore rules are not filters. A list query is allowed only
/// when the rule can be proven from the query's own constraints, and a
/// pattern on the document id never can be, so a `read` or `list` rule that
/// rests on `.matches(` refused every list query, the owner's included: the
/// Art. 15 export and the recipe scrub of a person's own weeks failed that
/// way. An id pattern belongs in `allow get`; `list` reads a stored field.
void main() {
  test('no read or list rule in firestore.rules rests on an id pattern', () {
    final source = File('firestore.rules').readAsStringSync();
    final code = source
        .split('\n')
        .map((line) {
          final i = line.indexOf('//');
          return i < 0 ? line : line.substring(0, i);
        })
        .join('\n');

    final statement = RegExp(r'allow\s+([a-z,\s]+?)\s*:\s*if([^;]*);');
    final violations = <String>[];
    for (final m in statement.allMatches(code)) {
      final methods = m.group(1)!.split(',').map((s) => s.trim()).toSet();
      final condition = m.group(2)!;
      if (!methods.contains('read') && !methods.contains('list')) continue;
      if (!condition.contains('.matches(')) continue;
      if (condition.contains('resource.data')) continue;
      final line = '\n'.allMatches(code.substring(0, m.start)).length + 1;
      violations.add('firestore.rules:$line');
    }

    expect(
      violations,
      isEmpty,
      reason:
          'A read/list rule that only matches the document id refuses every '
          'list query. Split it into `allow get` (the id pattern) and '
          '`allow list` on a stored owner field.\n'
          'Violations:\n${violations.join('\n')}',
    );
  });
}
