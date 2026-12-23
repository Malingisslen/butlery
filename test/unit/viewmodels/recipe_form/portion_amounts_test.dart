import 'package:butlery/viewmodels/recipe_form/portion_amounts.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const loaded = ['400 g mjöl', '2 ägg', 'salt', ''];
  late PortionAmounts amounts;

  setUp(() => amounts = PortionAmounts()..reset(4));

  PortionAmountsStatus status(int? portions, [List<String> lines = loaded]) =>
      amounts.status(portions, lines);

  group('the row', () {
    test('is offered only when the number differs from the basis', () {
      expect(status(4), PortionAmountsStatus.hidden);
      expect(status(8), PortionAmountsStatus.offer);
    });

    test('is hidden without a number, a basis or ingredients', () {
      expect(status(null), PortionAmountsStatus.hidden);
      expect(status(150), PortionAmountsStatus.hidden);
      expect(status(8, const ['', '  ']), PortionAmountsStatus.hidden);
      for (final unknown in [null, 0]) {
        amounts.reset(unknown);
        expect(status(8), PortionAmountsStatus.hidden);
      }
    });
  });

  test('recalculates as the portion scaler does and keeps blank lines', () {
    final result = amounts.recalculate(8, loaded);

    expect(result, [
      ...PortionScalerLogic.scaleIngredients(
        loaded.sublist(0, 3),
        4,
        8,
        false,
      ),
      '',
    ]);
    expect(result.first, '800 g mjöl');
    expect(result[2], 'salt');
    expect(amounts.basis, 8);
    expect(status(8, result), PortionAmountsStatus.recalculated);
  });

  test('several recalculations scale from the loaded amounts', () {
    const lines = ['1 dl grädde', '3 ägg'];
    var now = amounts.recalculate(3, lines);
    now = amounts.recalculate(7, now);
    expect(now, PortionScalerLogic.scaleIngredients(lines, 4, 7, false));
    now = amounts.recalculate(4, now);
    expect(now, lines);
  });

  test('a unit change on the way does not carry into the next one', () {
    const lines = ['5 dl vatten'];
    final one = amounts.recalculate(1, amounts.recalculate(8, lines));

    expect(one, PortionScalerLogic.scaleIngredients(lines, 4, 1, false));
  });

  test('Ångra gives back the previous amounts and the offer', () {
    final eight = amounts.recalculate(8, loaded);
    final twelve = amounts.recalculate(12, eight);

    final undone = amounts.undo(12, twelve);

    expect(undone, eight);
    expect(amounts.basis, 8);
    expect(status(12, undone), PortionAmountsStatus.offer);
    // And the next recalculation still starts from what was loaded.
    expect(amounts.recalculate(4, undone), loaded);
  });

  group('a line typed by hand', () {
    test('after recalculating withdraws Ångra', () {
      final edited = amounts.recalculate(8, loaded)..[0] = '750 g mjöl';

      expect(status(8, edited), PortionAmountsStatus.hidden);
      expect(amounts.undo(8, edited), edited);
      expect(amounts.basis, 8);
    });

    test('is taken as stated for the number the other amounts are', () {
      final edited = amounts.recalculate(8, loaded)..[0] = '750 g mjöl';

      final four = amounts.recalculate(4, edited);

      expect(
        four.first,
        PortionScalerLogic.scaleIngredients(['750 g mjöl'], 8, 4, false).single,
      );
      expect(four.sublist(1), loaded.sublist(1));
    });

    test('before recalculating is scaled from what was typed', () {
      final result = amounts.recalculate(8, const ['100 g smör']);
      expect(result, ['200 g smör']);
    });

    test('added after recalculating also withdraws Ångra', () {
      final added = [...amounts.recalculate(8, loaded), '1 dl mjölk'];
      expect(status(8, added), PortionAmountsStatus.hidden);
    });
  });

  test('a blank line added afterwards leaves Ångra', () {
    final result = [...amounts.recalculate(8, loaded), ''];
    expect(status(8, result), PortionAmountsStatus.recalculated);
    expect(amounts.undo(8, result), [...loaded, '']);
  });
}
