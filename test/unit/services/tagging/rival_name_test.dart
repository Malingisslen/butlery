import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/rival_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  IngredientData food(
    String name,
    Set<String> properties, {
    List<String> aliases = const [],
  }) => IngredientData(
    id: name,
    swedish: name,
    english: '',
    group: 'other',
    properties: properties,
    aliasesSv: aliases,
  );

  test('phrases hold what is written, the runs around the food, and it', () {
    expect(
      RivalName.phrases('300 g Quorn, (fina)  bitar', 'Quorn bitar', 'Quorn'),
      [
        'quorn bitar',
        '300 g quorn fina',
        'g quorn fina bitar',
        '300 g quorn',
        'g quorn fina',
        'quorn fina bitar',
        'g quorn',
        'quorn fina',
        'quorn',
      ],
    );
    expect(RivalName.phrases('pannkaka', 'pannkaka', 'pannkaka'), ['pannkaka']);
    // A single word of the line is no phrase of its own.
    expect(RivalName.phrases('quornfärs', 'x', 'quorn'), ['x', 'quorn']);
    expect(RivalName.phrases('', '', ''), isEmpty);
    expect(RivalName.phrases('ris', '', ''), isEmpty);
  });

  final plain = food('quorn', {'plant-based'});
  final withEgg = food('quornbitar', {'egg'});

  bool rival(
    String written,
    IngredientData hit,
    Map<String, List<IngredientData>> owners,
  ) => RivalName.isNamed(
    line: written,
    written: written,
    name: written.split(' ').contains('wine') ? 'rice wine' : 'quorn',
    hit: hit,
    owners: owners,
  );

  test('another food with an allergen the match lacks is a rival', () {
    final owners = {
      'quorn bitar': [withEgg],
    };
    expect(rival('quorn bitar', plain, owners), isTrue);
    expect(rival('frysta quorn bitar', plain, owners), isTrue);
    expect(rival('quorn', plain, owners), isFalse);
  });

  test('a longer name than the own one is still a rival', () {
    expect(
      RivalName.isNamed(
        line: '300 g fin quorn bitar',
        written: 'fin quorn',
        name: 'quorn',
        hit: food('fin quorn', const {}),
        owners: {
          'quorn bitar': [withEgg],
        },
      ),
      isTrue,
    );
  });

  test('the line is read when the parser cut the name', () {
    expect(
      RivalName.isNamed(
        line: '300 g quorn bitar',
        written: 'quorn',
        name: 'quorn',
        hit: plain,
        owners: {
          'quorn bitar': [withEgg],
        },
      ),
      isTrue,
    );
  });

  test('another kind of meat is no rival to a meat', () {
    for (final (hit, expected) in [
      (food('nöt', {'meat', 'beef'}), false),
      (food('soja', {'soy'}), true),
    ]) {
      expect(
        rival('quorn bitar', hit, {
          'quorn bitar': [
            food('blandat', {'meat', 'pork'}),
          ],
        }),
        expected,
      );
    }
    expect(
      rival('quorn bitar', food('nöt', {'meat', 'beef'}), {
        'quorn bitar': [
          food('blandat', {'meat', 'pork', 'egg'}),
        ],
      }),
      isTrue,
    );
  });

  test('meat and animal products count, other properties do not', () {
    for (final (property, expected) in [
      ('meat', true),
      ('animal-product', true),
      ('processed', false),
      ('sulfites', false),
    ]) {
      expect(
        rival('quorn bitar', plain, {
          'quorn bitar': [
            food('x', {property}),
          ],
        }),
        expected,
        reason: property,
      );
    }
  });

  test('a food with nothing the match lacks is no rival', () {
    final hit = food('annan', {'egg', 'dairy'});
    expect(
      rival('quorn bitar', hit, {
        'quorn bitar': [withEgg],
      }),
      isFalse,
    );
  });

  test("the match's first name settles it, also over a shorter phrase", () {
    final hit = food('rice wine vinegar', const {});
    final owners = {
      'rice wine': [
        food('risvin', {'egg'}),
      ],
      'rice wine vinegar': [
        food('annat', {'egg'}),
      ],
    };
    expect(rival('mild rice wine vinegar', hit, owners), isFalse);
    expect(rival('mild rice wine', hit, owners), isTrue);
  });

  test('a second name that another food shares settles nothing', () {
    final hit = food('tempé', {'soy'}, aliases: ['indonesian soy']);
    IngredientData sweetSoy(Set<String> properties) =>
        food('ketjap manis', properties, aliases: ['indonesian soy']);
    expect(
      rival('indonesian soy', hit, {
        'indonesian soy': [
          hit,
          sweetSoy({'soy', 'contains-gluten'}),
        ],
      }),
      isTrue,
    );
    expect(
      rival('indonesian soy', hit, {
        'indonesian soy': [
          hit,
          sweetSoy({'soy'}),
        ],
      }),
      isFalse,
    );
  });
}
