import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/menu/reheat_rule.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

({int right, int wrong, int missed, List<String> notes}) _score(String file) {
  final rows =
      jsonDecode(File('test/fixtures/reheat/$file').readAsStringSync())
          as List<dynamic>;
  var right = 0, wrong = 0, missed = 0;
  final notes = <String>[];
  for (final row in rows.cast<Map<String, dynamic>>()) {
    final says = ReheatRule.suitsText(
      title: row['title'] as String,
      lines: (row['lines'] as List).cast<String>(),
      tags: ((row['tags'] as List?) ?? const []).cast<String>().toSet(),
    );
    final good = row['good'] as bool;
    if (says && good) right++;
    if (says && !good) {
      wrong++;
      notes.add('WRONG ${row['title']}');
    }
    if (!says && good) {
      missed++;
      notes.add('MISSED ${row['title']}');
    }
  }
  return (right: right, wrong: wrong, missed: missed, notes: notes);
}

void main() {
  for (final file in [
    'known_dinners.json',
    'unseen_dinners.json',
    'unseen_dinners_2.json',
  ]) {
    test('$file: at most 1 of 20 approved is wrong, 7 of 10 are found', () {
      final s = _score(file);
      printOnFailure('$file $s');
      expect(s.wrong * 20, lessThanOrEqualTo(s.right + s.wrong));
      expect(s.right * 10, greaterThanOrEqualTo((s.right + s.missed) * 7));
    });
  }

  test('egg in the sauce says no, aubergine does not', () {
    bool suits(String row) => ReheatRule.suitsText(
      title: 'Krämig vardagsfavorit',
      lines: ['500 g kycklingfilé', '3 dl grädde', row],
    );

    expect(suits('1 lök'), isTrue);
    expect(suits('2 ägg'), isFalse);
    expect(suits('ägg, kokta'), isFalse);
    expect(suits('1 äggplanta'), isTrue);
  });

  group('the user\'s own word on a recipe', () {
    Recipe recipe(
      String title, {
      Set<String> auto = const {},
      TagOverrides? own,
    }) {
      final base = RecipeFactory.build(id: 'r1', title: title);
      return Recipe(
        core: base.core.copyWith(
          tagResult: TagResult(
            tags: auto,
            allergenStatus: const {},
            dietaryStatus: const {},
            coverage: 1.0,
            generatedAt: DateTime(2026),
          ),
        ),
        type: base.type,
      ).copyWith(tagOverrides: own);
    }

    test('a stew suits, unless the user took the tag away', () {
      expect(ReheatRule.suits(recipe('Köttgryta')), isTrue);
      expect(
        ReheatRule.suits(
          recipe(
            'Köttgryta',
            own: const TagOverrides(removedTags: {ReheatRule.tag}),
          ),
        ),
        isFalse,
      );
    });

    test('the automatic tag alone does not make fried fish suit', () {
      expect(
        ReheatRule.suits(recipe('Stekt torsk', auto: {ReheatRule.tag})),
        isFalse,
      );
    });

    test('a user adding the tag suits whatever the dish is', () {
      expect(
        ReheatRule.suits(
          recipe(
            'Stekt torsk',
            own: const TagOverrides(addedTags: {ReheatRule.tag}),
          ),
        ),
        isTrue,
      );
    });
  });
}
