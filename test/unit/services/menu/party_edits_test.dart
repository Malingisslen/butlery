/// BUT-2546: making a party, its needs, and what a wish asks for.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

import '../../../test_support/party_fixtures.dart';

const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;

void main() {
  final empty = partyWeek();

  group('make', () {
    test('marks the day and always stores the count', () {
      final made = PartyEdits.make(empty, day: _sat, count: 8);

      expect(made.parties, {_sat: <String>{}});
      expect(made.eaterCountFor(_sat, _middag), 8);
    });

    test('keeps the needs when the count changes, and changes nothing when '
        'nothing differs', () {
      final party = saturdayParty(needs: nutFree);

      expect(PartyEdits.make(party, day: _sat, count: 6).parties, {
        _sat: nutFree,
      });
      expect(
        identical(PartyEdits.make(party, day: _sat, count: 8), party),
        isTrue,
      );
    });

    test('is refused on a box at the middag and for a count out of range', () {
      final boxed = empty.copyWith(
        lunchboxes: {
          (day: _sat, slot: _middag): const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.mon,
          ),
        },
      );

      expect(
        identical(PartyEdits.make(boxed, day: _sat, count: 8), boxed),
        isTrue,
      );
      expect(
        identical(PartyEdits.make(empty, day: _sat, count: 0), empty),
        isTrue,
      );
    });
  });

  group('needs', () {
    test('take the app\'s keys only and keep one it does not know', () {
      final plan = partyWeek(
        parties: {
          _sat: {'nytt', 'gluten'},
        },
      );

      final set = PartyEdits.withNeeds(
        plan,
        day: _sat,
        needs: {'nötter', 'halal'},
      );

      expect(set.storedNeedsOn(_sat), {'nötter', 'nytt'});
    });

    test('are refused without a party', () {
      expect(
        identical(
          PartyEdits.withNeeds(empty, day: _sat, needs: nutFree),
          empty,
        ),
        isTrue,
      );
    });
  });

  group('what a wish says', () {
    WeeklyMenuPlan wish(
      EaterCountPin pin, {
      WeeklyMenuPlan? on,
      int? householdSize = 4,
    }) => WeeklyMenuPlanService.withWishCounts(on ?? empty, [
      pin,
    ], householdSize: householdSize);

    EaterCountPin partyPin(int? count, {bool guests = false}) => EaterCountPin(
      weekdayIndex: 6,
      mealType: 'middag',
      count: count,
      isParty: true,
      besideHousehold: guests,
    );

    test('a party with a count is that many', () {
      final made = wish(partyPin(10));

      expect(made.isPartyOn(_sat), isTrue);
      expect(made.eaterCountFor(_sat, _middag), 10);
    });

    test('guests come beside the household, and no count means the '
        'household', () {
      expect(
        wish(partyPin(3, guests: true)).eaterCountFor(_sat, _middag),
        7,
      );
      expect(wish(partyPin(null)).eaterCountFor(_sat, _middag), 4);
      expect(
        wish(
          partyPin(null),
          on: saturdayParty(),
        ).eaterCountFor(_sat, _middag),
        8,
      );
    });

    test('a count without a party makes none', () {
      final counted = wish(
        const EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: 10),
      );

      expect(counted.parties, isNull);
      expect(counted.eaterCountFor(_sat, _middag), 10);
    });
  });
}
