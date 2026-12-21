import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/notifications/thaw_rule.dart';

// Names are lines from verified cookbook recipes (measured 2026-12-21 on 100
// of them): what the rule must read as thawable and what it must leave alone.
void main() {
  group('ThawRule.kindOf', () {
    test('reads food that is thawed', () {
      const expected = {
        'mager fläskfärs': ThawKind.mince,
        'kilo lammfärs eller fläskfärs': ThawKind.mince,
        'hela reko kycklingar': ThawKind.poultry,
        'tillagat kycklingbröst': ThawKind.poultry,
        'benfritt kycklingkött': ThawKind.poultry,
        'gösfilé': ThawKind.fish,
        'bitar pangasiusfilé': ThawKind.fish,
        'fiskfilé (gös, torsk eller kolja)': ThawKind.fish,
        'filé av rödtunga eller gös eller rödspätta': ThawKind.fish,
        'hg räkor': ThawKind.shellfish,
        'nät blåmusslor': ThawKind.shellfish,
        'vitt bröd, gärna bakat med surdeg': ThawKind.bread,
        'chorizokorvar': ThawKind.sausage,
        'pancetta eller bacon': ThawKind.sausage,
        'högrev med ben': ThawKind.meat,
        'kilo fin lammbringa i mindre bitar': ThawKind.meat,
      };
      for (final entry in expected.entries) {
        expect(ThawRule.kindOf(entry.key), entry.value, reason: entry.key);
      }
    });

    test('never counts what is cooked frozen', () {
      for (final name in [
        'ärtor',
        'färsk spenat',
        'blåbär, frysta eller färska',
        'färska eller frysta hallon (halvtinade)',
        'majs',
        'broccoli',
        'jordgubbar',
      ]) {
        expect(ThawRule.kindOf(name), isNull, reason: name);
      }
    });

    test('fresh herbs are not mince', () {
      expect(ThawRule.kindOf('färsk koriander'), isNull);
      expect(ThawRule.kindOf('hackad färsk persilja'), isNull);
      expect(ThawRule.kindOf('färskt vitkålshuvud'), isNull);
    });

    test('leaves stock, sauces, crumbs and tins alone', () {
      for (final name in [
        'köttbuljong',
        'koncentrerad kycklingfond',
        'thailändsk fisksås',
        'fint ströbröd',
        'burk musslor i vatten',
        'cashewnötter',
        'hasselnötter',
      ]) {
        expect(ThawRule.kindOf(name), isNull, reason: name);
      }
    });
  });

  group('freezer match', () {
    final byKind = ThawRule.freezerByKind(['köttfärs', 'ärtor', 'laxfilé']);

    test('keeps only the thawable freezer items', () {
      expect(byKind, {ThawKind.mince: 'köttfärs', ThawKind.fish: 'laxfilé'});
    });

    test('a dish needs thawing when it uses the same kind as the freezer', () {
      expect(
        ThawRule.freezerItemFor(
          ingredientNames: ['lök', 'nötfärs', 'tomat'],
          freezerByKind: byKind,
        ),
        'köttfärs',
      );
    });

    test('peas in the freezer and in the dish give no reminder', () {
      expect(
        ThawRule.freezerItemFor(
          ingredientNames: ['ärtor', 'ris'],
          freezerByKind: byKind,
        ),
        isNull,
      );
    });

    test('a thawable in the dish but not in the freezer gives none', () {
      expect(
        ThawRule.freezerItemFor(
          ingredientNames: ['hg räkor'],
          freezerByKind: byKind,
        ),
        isNull,
      );
    });
  });
}
