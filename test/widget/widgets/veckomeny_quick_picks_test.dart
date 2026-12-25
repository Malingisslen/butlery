// BUT-2498: quick picks on an empty week.

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/widgets/menu/veckomeny_quick_picks.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  group('dinnersLeftThisWeek', () {
    test('Monday asks for seven, today included', () {
      expect(
        VeckomenyQuickPicks.dinnersLeftThisWeek(DateTime(2026, 11, 23)),
        7,
      );
    });
    test('Sunday asks for one', () {
      expect(
        VeckomenyQuickPicks.dinnersLeftThisWeek(DateTime(2026, 11, 29)),
        1,
      );
    });

    // meny-inkop 3d: the number in the field is the middag days left.
    test('with weekday middagar, Wednesday asks for three', () {
      expect(
        VeckomenyQuickPicks.dinnersLeftThisWeek(DateTime(2026, 11, 25), {
          DayOfWeek.mon,
          DayOfWeek.tue,
          DayOfWeek.wed,
          DayOfWeek.thu,
          DayOfWeek.fri,
        }),
        3,
      );
    });
    test('with no middag day left it falls back to the days left', () {
      expect(
        VeckomenyQuickPicks.dinnersLeftThisWeek(DateTime(2026, 11, 28), {
          DayOfWeek.mon,
        }),
        2,
      );
    });
  });

  group('the prompt a quick pick sends', () {
    test('"5 middagar snabba" is five dinners of 30 minutes at most', () async {
      final lexicon = await const CodeLexiconProvider().load();
      final parsed = MenuConstraintParser.parse('5 middagar snabba', lexicon);
      final slot = parsed.slotRequests.single;
      expect(slot.mealType, 'middag');
      expect(slot.totalCount, 5);
      expect(slot.subRequests.single.maxTimeMinutes, 30);
    });
  });

  test(
    '"1 middag snabba", asked on a Sunday, is one dinner of 30 minutes',
    () async {
      final lexicon = await const CodeLexiconProvider().load();
      final slot = MenuConstraintParser.parse(
        '1 middag snabba',
        lexicon,
      ).slotRequests.single;
      expect(slot.totalCount, 1);
      expect(slot.subRequests.single.maxTimeMinutes, 30);
    },
  );

  group('VeckomenyQuickPicks', () {
    Future<List<MenuWishFill>> pump(
      WidgetTester tester, {
      DateTime? now,
      String? activeSourceId,
    }) async {
      final picks = <MenuWishFill>[];
      await withClock(Clock.fixed(now ?? DateTime(2026, 11, 25)), () async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: VeckomenyQuickPicks(
              activeSourceId: activeSourceId,
              onPick: picks.add,
            ),
          ),
        );
      });
      return picks;
    }

    testWidgets('shows the heading and both chips, and none for one pan', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('FÄRDIGA ÖNSKEMÅL'), findsOneWidget);
      expect(find.text('Snabb vecka'), findsOneWidget);
      expect(find.text('Använd det jag har hemma'), findsOneWidget);
      expect(find.textContaining('panna'), findsNothing);
    });

    testWidgets('Snabb vecka hands over fast dinners, without pantry focus', (
      tester,
    ) async {
      final picks = await pump(tester);
      await tester.tap(find.text('Snabb vecka'));
      expect(picks, [
        const MenuWishFill(
          text: '5 middagar snabba',
          pantryFocus: false,
          sourceId: VeckomenyQuickPicks.fastSourceId,
        ),
      ]);
    });

    testWidgets('Storsparvecka stands right after Säkra kort and asks for '
        'cheap middagar', (tester) async {
      final picks = await pump(tester);
      double left(String label) => tester.getTopLeft(find.text(label)).dx;
      expect(left('Säkra kort') < left('Storsparvecka'), isTrue);
      expect(
        left('Storsparvecka') < left('Använd det jag har hemma'),
        isTrue,
      );

      await tester.tap(find.text('Storsparvecka'));
      expect(picks, [
        const MenuWishFill(
          text: '5 billiga middagar',
          pantryFocus: false,
          sourceId: VeckomenyQuickPicks.thriftSourceId,
        ),
      ]);
    });

    testWidgets('Säkra kort stands right after Snabb vecka and asks for the '
        'open middagar', (tester) async {
      final picks = await pump(tester);
      final fast = tester.getTopLeft(find.text('Snabb vecka')).dx;
      final safe = tester.getTopLeft(find.text('Säkra kort')).dx;
      final pantry = tester
          .getTopLeft(find.text('Använd det jag har hemma'))
          .dx;
      expect(fast < safe && safe < pantry, isTrue);

      await tester.tap(find.text('Säkra kort'));
      expect(picks, [
        const MenuWishFill(
          text: '5 middagar säkra kort',
          pantryFocus: false,
          sourceId: VeckomenyQuickPicks.safeSourceId,
        ),
      ]);
      final lexicon = await tester.runAsync(
        () => const CodeLexiconProvider().load(),
      );
      final parsed = MenuConstraintParser.parse(picks.single.text, lexicon!);
      expect(parsed.novelty.safeOnly, isTrue);
      expect(parsed.slotRequests.single.totalCount, 5);
    });

    testWidgets('on a Sunday both chips ask for one dinner, in the singular', (
      tester,
    ) async {
      final picks = await pump(tester, now: DateTime(2026, 11, 29));
      await tester.tap(find.text('Snabb vecka'));
      await tester.tap(find.text('Använd det jag har hemma'));
      expect(picks.map((p) => (p.text, p.pantryFocus)), [
        ('1 middag snabba', false),
        ('1 middag', true),
      ]);
    });

    testWidgets('Snabb vecka counts the open middagar it is told, not the '
        'days left', (tester) async {
      final picks = <MenuWishFill>[];
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: VeckomenyQuickPicks(onPick: picks.add, dinnerCount: 3),
        ),
      );
      await tester.tap(find.text('Snabb vecka'));
      expect(picks.single.text, '3 middagar snabba');
    });

    testWidgets('the pantry chip sets the pantry focus', (tester) async {
      final picks = await pump(tester);
      await tester.tap(find.text('Använd det jag har hemma'));
      expect(picks.single.text, '5 middagar');
      expect(picks.single.pantryFocus, isTrue);
      expect(picks.single.sourceId, VeckomenyQuickPicks.pantrySourceId);
    });

    testWidgets('only the chip named by activeSourceId is selected', (
      tester,
    ) async {
      await pump(tester, activeSourceId: VeckomenyQuickPicks.pantrySourceId);
      bool selected(String label) => tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, label))
          .selected;
      expect(selected('Använd det jag har hemma'), isTrue);
      expect(selected('Snabb vecka'), isFalse);
    });

    testWidgets('a chip is a selectable button for a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, activeSourceId: VeckomenyQuickPicks.fastSourceId);
      expect(
        tester.getSemantics(find.widgetWithText(FilterChip, 'Snabb vecka')),
        matchesSemantics(
          label: 'Snabb vecka',
          isButton: true,
          hasSelectedState: true,
          isSelected: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });
  });
}
