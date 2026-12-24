import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/dried_fruit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  IngredientData food(
    String name, {
    String? id,
    String group = 'other',
    Set<String> properties = const {},
  }) => IngredientData(
    id: id ?? name,
    swedish: name,
    english: '',
    group: group,
    properties: properties,
  );

  final apricot = food('aprikos', group: 'fruit/stone');

  bool marked(
    String line, {
    IngredientData? hit,
    List<String> others = const [],
  }) => DriedFruit.mark(
    line,
    'aprikos',
    hit ?? apricot,
    others: others,
  ).hasProperty(DriedFruit.property);

  test('fruit the row calls dried is marked', () {
    for (final line in [
      'torkade aprikoser',
      '100 g Torkad aprikos',
      'dried apricots',
      'soltorkade aprikoser',
    ]) {
      expect(marked(line), isTrue, reason: line);
    }
  });

  test('fresh, freeze-dried and unsulphured fruit is not', () {
    for (final line in [
      'aprikoser',
      'frystorkade aprikoser',
      'freeze-dried apricots',
      'osvavlade torkade aprikoser',
      'unsulphured dried apricots',
    ]) {
      expect(marked(line), isFalse, reason: line);
    }
  });

  test('only fruit is marked', () {
    expect(marked('torkad timjan', hit: food('timjan')), isFalse);
  });

  test('the drying of another food on the row is not the fruit\'s', () {
    expect(
      marked('aprikos och torkad timjan', others: ['torkad timjan']),
      isFalse,
    );
    expect(
      marked('torkad aprikos och torkad timjan', others: ['torkad timjan']),
      isTrue,
    );
    // The other name holds this one, so it does not say whose the drying is.
    expect(
      marked(
        'kyckling med torkade aprikoser',
        others: ['torkade aprikoser'],
      ),
      isTrue,
    );
  });

  test('a registry row of dried fruit may hold sulfites, but not dates', () {
    expect(
      DriedFruit.mayBeSulphured(food('russin', group: 'fruit/dried')),
      isTrue,
    );
    expect(
      DriedFruit.mayBeSulphured(
        food('dadlar', id: 'dates-medjool', group: 'fruit/dried'),
      ),
      isFalse,
    );
    expect(DriedFruit.mayBeSulphured(apricot), isFalse);
    expect(
      DriedFruit.mayBeSulphured(
        food('aprikos', properties: {DriedFruit.property}),
      ),
      isTrue,
    );
  });
}
