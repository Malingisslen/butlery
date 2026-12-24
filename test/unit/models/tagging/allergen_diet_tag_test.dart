/// A tag about an allergen or a diet never travels between an owner and
/// someone they invited (BUT-2660). The server and the app each hold the list,
/// so it is compared here rather than trusted to stay the same.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/allergen_diet_tag.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';

void main() {
  final server = File(
    'functions/src/recipes/invited-recipe-copy.ts',
  ).readAsStringSync();

  test('the words are the ones the server uses', () {
    final list = RegExp(
      r'ALLERGEN_AND_DIET_WORDS = new Set\(\[(.*?)\]\)',
      dotAll: true,
    ).firstMatch(server)!.group(1)!;
    final words = {
      for (final m in RegExp('"([^"]+)"').allMatches(list)) m.group(1)!,
    };
    expect(words, isNotEmpty);
    expect(allergenAndDietWords, words);
  });

  test('the "free from" pattern is the one the server uses', () {
    final pattern = RegExp(
      r'const STATES_FREEDOM =\s*/(.*)/;',
    ).firstMatch(server)!.group(1);
    expect(statesFreedom.pattern, pattern);
  });

  test('every allergen and diet the app knows is refused as a tag', () {
    for (final key in [
      for (final a in AllergenConfig.all) a.key,
      for (final d in DietaryConfig.all) d.key,
    ]) {
      expect(isAllergenOrDietTag(key), isTrue, reason: key);
    }
  });

  test('reads a tag whatever its case and spaces, and lets others through', () {
    for (final tag in [
      ' Mjölk ',
      'GLUTENFRI',
      'nötfritt',
      'utan ägg',
      'innehåller soja',
      'vegansk',
      'veganskt',
      'gluten free',
    ]) {
      expect(isAllergenOrDietTag(tag), isTrue, reason: tag);
    }
    for (final tag in ['snabbt', 'fredag', 'pasta', 'fika', 'grillat']) {
      expect(isAllergenOrDietTag(tag), isFalse, reason: tag);
    }
  });
}
