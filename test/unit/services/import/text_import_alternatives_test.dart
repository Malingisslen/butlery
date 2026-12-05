import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/di/test_service_locator.dart';

// BUT-2549: a parenthesis that offers another ingredient is part of the row,
// since the allergen verdict reads the row; one that describes the food is
// cleaned away as before.
void main() {
  test('a row keeps the alternative it offers in parentheses', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await TestServiceLocator.initialize();
    final result = await TextImportStrategy().import(
      'Kaka\n4 portioner\nIngredienser\n100 g margarin (eller smör)\n'
      '2 dl mjölk (kall)\n3 dl mjöl (t.ex. vetemjöl)\n'
      '50 g smör eller (margarin)\nGör så här\n'
      'Blanda allt och grädda.\n',
    );
    final rows = result.recipe!.ingredients;
    expect(rows, contains('100 g margarin (eller smör)'));
    expect(rows, contains('3 dl mjöl (t.ex. vetemjöl)'));
    expect(rows, contains('2 dl mjölk'));
    expect(rows, contains('50 g smör eller (margarin)'));
  });
}
