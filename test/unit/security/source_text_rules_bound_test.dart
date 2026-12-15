/// Källtext: the longest page text the app keeps (`kMaxSourceTextChars`,
/// cut in UTF-16 units by `captureSourceText`) and the bound
/// `firestore.rules` puts on `users/{uid}/recipe_source_texts` are one
/// number, so a captured text is never refused. `string.size()` counts UTF-16
/// units, measured in the emulator
/// (functions/src/__tests__/recipe-source-texts-rules.test.ts).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/source_text_capture.dart';

String _block(String rules, String anchor) {
  final start = rules.indexOf(anchor);
  expect(start, isNot(-1), reason: '"$anchor" is gone from firestore.rules');
  final end = rules.indexOf('\n      }\n', start);
  return rules.substring(start, end);
}

void main() {
  final rules = File('firestore.rules').readAsStringSync();

  test('the rules bound is kMaxSourceTextChars', () {
    final validator = _block(rules, 'function recipeSourceTextWriteValid');
    final bound = RegExp(
      r'data\.text\.size\(\)\s*<=\s*(\d+)',
    ).firstMatch(validator);
    expect(bound, isNotNull, reason: 'the size bound is gone');
    expect(int.parse(bound!.group(1)!), kMaxSourceTextChars);
  });

  test('the block is owner-only, with no admin and no catch-all write', () {
    final block = _block(rules, 'match /recipe_source_texts/{recipeId}');
    expect(block, contains('allow read, delete: if isOwner(userId);'));
    expect(block, contains('allow create, update: if isOwner(userId)'));
    expect(block, contains('recipeSourceTextWriteValid(userId, recipeId)'));
    expect(block, isNot(contains('isAdmin')));
    expect(block, isNot(contains('allow write')));
    expect(block, isNot(contains('allow read, write')));
    final validator = _block(rules, 'function recipeSourceTextWriteValid');
    expect(validator, isNot(contains('isAdmin')));
  });

  test('no collection-group rule matches the collection', () {
    final groupMatches = RegExp(
      r'match /\{path=\*\*\}/(\w+)/',
    ).allMatches(rules).map((m) => m.group(1)).toSet();
    expect(groupMatches, isNot(contains('recipe_source_texts')));
    expect(rules, isNot(contains('{path=**}/recipe_source_texts')));
  });
}
