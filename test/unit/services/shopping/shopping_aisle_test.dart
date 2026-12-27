/// BUT-2744: common foods from Swedish and English recipes land in an aisle
/// on the shopping list, and a short word inside another food does not decide.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/shopping_aisle.dart';

void _expectAisle(String aisle, List<String> names) {
  for (final name in names) {
    test('"$name" is $aisle', () => expect(ShoppingAisle.of(name), aisle));
  }
}

void main() {
  group('a food named after another food', () {
    _expectAisle(ShoppingCategory.pantry, [
      'kycklingfond',
      'fiskbuljong',
      'fisksås',
      'ostronsås',
      'mandelsmör',
      'peanut butter',
      'smörgåsgurka',
      'tomatketchup',
      'risvinäger',
      'harissa',
      'chicken broth',
      'svartvinbärsgelé',
    ]);
    _expectAisle(ShoppingCategory.spices, [
      'vitlökspulver',
      'kycklingkrydda',
      'citronpeppar',
      'senapsfrön',
      'chiliflakes',
      'torkad persilja',
      'Persilja torkad',
      'rökt paprika',
    ]);
    _expectAisle(ShoppingCategory.dryGoods, [
      'potatismjöl',
      'majsstärkelse',
      'vitlöksolja',
      'almond flour',
      'flaxseeds',
      'pumpakärnor',
    ]);
    _expectAisle(ShoppingCategory.canned, ['tomatpuré', 'krossade tomater']);
    _expectAisle(ShoppingCategory.frozen, ['frysta räkor', 'fryst spenat']);
    _expectAisle(ShoppingCategory.veg, [
      'citrongräs',
      'äggplanta',
      'ostronskivling',
      'pepparrot',
      'sockerärtor',
      'smörgåskrasse',
      'färsk basilika',
      'haricots verts',
      'eggplant',
    ]);
    _expectAisle(ShoppingCategory.fish, ['koljafilé', 'ostron']);
    _expectAisle(ShoppingCategory.dairy, ['havredryck', 'sour cream']);
    _expectAisle(ShoppingCategory.snacks, ['pepparkakor', 'polkagris']);
  });

  group('a short word inside another food does not decide', () {
    for (final (food, aisle, others) in [
      (
        'chili',
        ShoppingCategory.veg,
        ['chilisås', 'chilipulver', 'chiliolja', 'chilinötter', 'chilibönor'],
      ),
      ('tofu', ShoppingCategory.veg, ['tofflor']),
      ('dill', ShoppingCategory.veg, ['quesadilla', 'dillchips', 'dillfrö']),
      (
        'majs',
        ShoppingCategory.canned,
        ['majskolv', 'majsmjöl', 'majschips', 'majskyckling', 'majstortilla'],
      ),
      (
        'ärtor',
        ShoppingCategory.frozen,
        ['kikärtor', 'gula ärtor', 'kycklinghjärta', 'kronärtskocka'],
      ),
      ('lax', ShoppingCategory.fish, ['flax seeds']),
      ('sej', ShoppingCategory.fish, ['sejd']),
      ('hjort', ShoppingCategory.meat, ['hjortron']),
      ('köttfärs', ShoppingCategory.meat, ['färsk timjan', 'färsk frukt']),
      ('stek', ShoppingCategory.meat, ['steklök', 'smör att steka i']),
      ('ättika', ShoppingCategory.pantry, ['rättika']),
      ('frukt', ShoppingCategory.fruit, ['chilifrukt', 'rotfrukter']),
      ('kanel', ShoppingCategory.spices, ['kanelsnäckor']),
      ('butter', ShoppingCategory.dairy, ['butternut', 'butter beans']),
      ('rom', ShoppingCategory.drinks, ['löjrom', 'romanesco', 'romansallad']),
      ('gin', ShoppingCategory.drinks, ['ginger', 'aubergine']),
    ]) {
      test(food, () {
        expect(ShoppingAisle.of(food), aisle);
        for (final other in others) {
          expect(ShoppingAisle.of(other), isNot(aisle), reason: other);
        }
      });
    }
  });

  group('a food named after a vegetable, a herb or milk', () {
    _expectAisle(ShoppingCategory.dryGoods, [
      'chick peas',
      'dried black-eyed peas',
      'dried green peas',
    ]);
    _expectAisle(ShoppingCategory.veg, ['färska ärtor', 'fresh peas']);
    _expectAisle(ShoppingCategory.frozen, ['green peas', 'frysta ärtor']);
    _expectAisle(ShoppingCategory.fish, ['vit fiskkött']);
    _expectAisle(ShoppingCategory.drinks, ['ginger ale', 'ginger beer']);
    _expectAisle(ShoppingCategory.snacks, [
      'after eight mint',
      'milk chocolate',
      'cheese crackers',
    ]);
    _expectAisle(ShoppingCategory.dairy, ['chocolate milk', 'cream cheese']);
    _expectAisle(ShoppingCategory.other, ['chili con carne']);
  });

  group('oil and what lies in it', () {
    _expectAisle(ShoppingCategory.dryGoods, ['rosmarinkryddad olivolja']);
    _expectAisle(ShoppingCategory.dairy, ['smör- rapsolja', 'smör och olja']);
    _expectAisle(ShoppingCategory.fish, ['tonfisk i olja']);
  });

  group('what to do with the food does not decide', () {
    _expectAisle(ShoppingCategory.dryGoods, [
      'torkade vita bönor som du själv blötlägger och kokar i förväg',
      'gröna linser som du blötlägger',
      'gula ärtor som blötläggs',
      'torkade kidneybönor',
    ]);
    _expectAisle(ShoppingCategory.canned, ['vita bönor']);
    _expectAisle(ShoppingCategory.meat, ['kalvlägg', 'fläsklägg', 'oxlägg']);
    _expectAisle(ShoppingCategory.dairy, ['vaktelägg', 'helägg', 'äggulor']);
  });

  group('soya and English coriander and cauliflower', () {
    _expectAisle(ShoppingCategory.pantry, ['soya', 'japansk soya', 'soja']);
    _expectAisle(ShoppingCategory.dairy, ['soya milk', 'soyamjölk']);
    _expectAisle(ShoppingCategory.canned, ['soyabönor']);
    _expectAisle(ShoppingCategory.spices, [
      'ground coriander',
      'coriander seeds',
    ]);
    _expectAisle(ShoppingCategory.veg, [
      'fresh chopped coriander',
      'coriander',
      'cauliflower florets',
    ]);
  });
}
