import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/family_rating.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/cook_quick_pool.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

Recipe _r(String id, int? minutes) =>
    RecipeFactory.build(id: id, title: id, timeMinutes: minutes);

const _roster = [
  HouseholdRosterMember(
    memberId: 'malin',
    type: HouseholdMemberType.user,
    displayName: 'Malin',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'elsa',
    type: HouseholdMemberType.profile,
    displayName: 'Elsa',
    isMinor: true,
  ),
];

List<String> _ids(List<Recipe> l) => l.map((r) => r.id).toList();

void main() {
  final pool = [_r('snabb', 30), _r('lång', 31), _r('okänd', null)];

  test('a child cooking keeps only recipes of at most 30 minutes', () {
    expect(
      _ids(cookQuickPool(pool: pool, cookId: 'elsa', roster: _roster)),
      ['snabb'],
    );
  });

  test('an adult cook, no cook or a cook not in the roster keeps the pool', () {
    for (final cook in ['malin', null, 'borta']) {
      expect(
        _ids(cookQuickPool(pool: pool, cookId: cook, roster: _roster)),
        ['snabb', 'lång', 'okänd'],
        reason: 'cook $cook',
      );
    }
  });

  test('a child cooking with no quick recipe keeps the whole pool', () {
    final slow = [_r('lång', 45), _r('okänd', null)];
    expect(
      _ids(cookQuickPool(pool: slow, cookId: 'elsa', roster: _roster)),
      ['lång', 'okänd'],
    );
  });
}
