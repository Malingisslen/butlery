/// This guard reads the RULES number and compares it to the Dart constant, so
/// an edit to either side alone reddens here. Whether some OTHER suite also
/// reddens is not a claim this file makes.
///
/// Comment-stripped for the same reason the allowlist guard is: the rules file
/// is read as raw text, so a commented-out cap would satisfy a naive match
/// while enforcing nothing.
///
/// Whether a capped function is APPLIED to both the create and the update limb
/// is a rules-behaviour question, proven on the emulator by
/// `functions/src/__tests__/weekly-menu-plans-rules.test.ts`; asserting it here
/// would make one red mean two things.
library;

import 'dart:io';

import 'package:butlery/models/ingredient_meanings.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/group_weekly_menu_plan.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rules_source.dart';

void main() {
  /// Both bounds are read the same way: pull the number out of the rules
  /// function's body, compare it to the Dart constant. Kept as one helper so a
  /// third capped array does not arrive with a third spelling of the check.
  void expectRulesCapMatches({
    required String rules,
    required String function,
    required int dartConstant,
    required String whatBreaks,
  }) {
    // RAW strings concatenated around the name, not an interpolated one. A
    // non-raw Dart string eats `\s` down to a bare `s`, which silently turns
    // this guard into a search for `functions+...` that matches nothing — and
    // an unmatched pattern reads as "the rule is gone", not as "the test is
    // broken".
    final match = RegExp(
      r'function\s+' +
          function +
          r'\s*\(\s*\)\s*\{[^}]*?\.size\(\)\s*<=\s*(\d+)',
    ).firstMatch(rules);

    expect(
      match,
      isNotNull,
      reason:
          '$function is gone from firestore.rules, or its body no longer '
          'bounds `.size()` with `<=`. Either the cap was removed or it was '
          'rewritten into a shape this guard cannot read. Do not delete this '
          'expectation to go green.',
    );

    expect(
      int.parse(match!.group(1)!),
      dartConstant,
      reason:
          'the two copies of this cap have drifted. Dart holds '
          '$dartConstant; firestore.rules accepts at most ${match.group(1)}. '
          '$whatBreaks',
    );
  }

  test('the contributor cap in firestore.rules matches the Dart constant', () {
    // Nothing in `lib/` reads this constant — unlike `maxEditTrailRows`, which
    // the service prunes to — so raising it denies nothing today.
    final rules = withoutCStyleComments(
      File('firestore.rules').readAsStringSync(),
    );

    expectRulesCapMatches(
      rules: rules,
      function: 'groupMenuContributorsWithinCap',
      dartConstant: GroupWeeklyMenuPlan.maxContributorUserIds,
      whatBreaks:
          'If the rules number is the smaller one, a plan whose contributor '
          'trail has grown past it can no longer be saved at all — and that '
          'array is what account erasure finds a departed member by.',
    );
  });

  test('the edit-trail cap in firestore.rules matches the Dart constant', () {
    final rules = withoutCStyleComments(
      File('firestore.rules').readAsStringSync(),
    );

    expectRulesCapMatches(
      rules: rules,
      function: 'groupMenuTrailWithinCap',
      dartConstant: GroupWeeklyMenuPlan.maxEditTrailRows,
      whatBreaks:
          'If the rules number is the smaller one, every save of a week past '
          'that many edits is DENIED and nothing else in the suite says so.',
    );
  });

  group(
    'the lineChoices bounds in firestore.rules match the Dart constants',
    () {
      final rules = withoutCStyleComments(
        File('firestore.rules').readAsStringSync(),
      );

      // These functions take arguments and bound several arrays each, so the
      // single-cap helper above cannot read them.
      String body(String function) {
        final match = RegExp(
          r'function\s+' + function + r'\s*\([^)]*\)\s*\{(.*?)\n\s*\}\n',
          dotAll: true,
        ).firstMatch(rules);
        expect(
          match,
          isNotNull,
          reason:
              '$function is gone from firestore.rules, or was rewritten '
              'into a shape this guard cannot read. Do not delete this '
              'expectation to go green.',
        );
        return match!.group(1)!;
      }

      int capOf(String body, String field) {
        final match = RegExp(
          r"\.get\('" +
              field +
              r"',\s*\[\]\)(?:\.concat\(\[\]\))?\.size\(\)\s*<=\s*(\d+)",
        ).firstMatch(body);
        expect(match, isNotNull, reason: 'no `<=` bound on $field');
        return int.parse(match!.group(1)!);
      }

      test('lines', () {
        final b = body('_isValidLineChoices');
        expect(capOf(b, 'lines'), kMaxChoosableLines);
        // Rules cannot loop, so every index the cap admits needs its own check.
        expect(b, contains("_choiceLinesOk(choices.get('lines', []))"));
        final checked = RegExp(r'_choiceLineOk\(lines,\s*(\d+)\)')
            .allMatches(body('_choiceLinesOk'))
            .map((m) => int.parse(m.group(1)!))
            .toSet();
        expect(
          checked,
          {for (var i = 0; i < kMaxChoosableLines; i++) i},
          reason: 'a line index the count cap admits is never checked',
        );
      });

      test('household answers on a tag result', () {
        final cap = RegExp(
          r'household\.answers\.size\(\)\s*<=\s*(\d+)',
        ).firstMatch(body('_isValidHouseholdTags'));
        expect(cap, isNotNull, reason: 'no `<=` bound on answers');
        expect(int.parse(cap!.group(1)!), kMaxHouseholdAnswers);
      });

      test('household ingredient meanings', () {
        final from = rules.indexOf('function ingredientMeaningWriteValid');
        expect(from, isNot(-1));
        final cap = RegExp(
          r'after\.size\(\)\s*<=\s*(\d+)',
        ).firstMatch(rules.substring(from));
        expect(int.parse(cap!.group(1)!), IngredientMeanings.maxEntries);
      });

      test('alternatives', () {
        expect(
          capOf(body('_choiceLineOk'), 'alternatives'),
          kMaxLineAlternatives,
        );
      });

      test('week variants', () {
        final bounded = body('weekVariantsBounded');
        final cap = RegExp(
          r'd\.variants\.size\(\)\s*<=\s*(\d+)',
        ).firstMatch(bounded);
        expect(cap, isNotNull, reason: 'no `<=` bound on variants');
        expect(int.parse(cap!.group(1)!), kMaxWeekVariants);
        final checked = RegExp(
          r'_weekVariantOk\(d\.variants,\s*(\d+)\)',
        ).allMatches(bounded).map((m) => int.parse(m.group(1)!)).toSet();
        expect(
          checked,
          {for (var i = 0; i < kMaxWeekVariants; i++) i},
          reason: 'a row index the count cap admits is never checked',
        );
        final chosen = RegExp(
          r'rows\[i\]\.chosen\.size\(\)\s*<=\s*(\d+)',
        ).firstMatch(body('_weekVariantOk'));
        expect(chosen, isNotNull, reason: 'no `<=` bound on chosen');
        expect(int.parse(chosen!.group(1)!), kMaxVariantChosenLength);
      });

      test('household week variants', () {
        final bounded = body('householdWeekVariantsOk');
        final cap = RegExp(
          r'v is list && v\.size\(\)\s*<=\s*(\d+)',
        ).firstMatch(bounded);
        expect(cap, isNotNull, reason: 'no `<=` bound on variants');
        expect(int.parse(cap!.group(1)!), kMaxHouseholdWeekVariants);
        final checked = RegExp(
          r'_householdVariantRowOk\(v\[(\d+)\], k\)',
        ).allMatches(bounded).map((m) => int.parse(m.group(1)!)).toSet();
        expect(
          checked,
          {for (var i = 0; i < kMaxHouseholdWeekVariants; i++) i},
          reason: 'a row index the count cap admits is never checked',
        );
        final chosen = RegExp(
          r"r\.chosen\.matches\('\(\?s\)\^\.\{0,(\d+)\}\$'\)",
        ).firstMatch(body('_householdVariantRowOk'));
        expect(chosen, isNotNull, reason: 'no length bound on chosen');
        expect(int.parse(chosen!.group(1)!), kMaxVariantChosenLength);
      });

      test('usual weeks', () {
        final b = body('usualWeeksOk');
        int sizeCap(String body, String list) {
          final match = RegExp(
            '\\b[uw]\\.$list\\.size\\(\\)\\s*<=\\s*(\\d+)',
          ).firstMatch(body);
          expect(match, isNotNull, reason: 'no `<=` bound on $list');
          return int.parse(match!.group(1)!);
        }

        expect(sizeCap(b, 'weeks'), UsualWeeks.maxWeeks);
        expect(sizeCap(b, 'people'), UsualWeeks.maxPeople);
        expect(sizeCap(b, 'picks'), UsualWeeks.maxPicks);
        expect(
          RegExp(
            r'usualWeekOk\(u\.weeks\[(\d+)\]',
          ).allMatches(b).map((m) => int.parse(m.group(1)!)).toSet(),
          {for (var i = 0; i < UsualWeeks.maxWeeks; i++) i},
          reason: 'a week the count cap admits is never checked',
        );
        final week = body('usualWeekOk');
        expect(sizeCap(week, 'away'), UsualWeeks.maxPeople);
        expect(week, contains('^.{1,${NamedUsualWeek.maxNameLength}}\$'));
        expect(week, contains('|${UsualWeeks.maxPeople})\$'));
      });

      test('free keys', () {
        final b = body('_isValidLineChoices');
        expect(capOf(b, 'freeAllergens'), kMaxChoiceKeys);
        expect(capOf(b, 'freeDiets'), kMaxChoiceKeys);
      });
    },
  );
}
