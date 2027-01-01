import 'package:butlery/services/tagging/registry_line.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('each recognised spelling resolves independently', () {
    for (final (raw, expected) in const [
      ('broccoli floret', 'broccoli'),
      ('eggs', 'egg'),
      ('2 eggs, beaten', '2 egg, beaten'),
      ('2 large eggs', '2 större ägg'),
      ('toasted sesame oil', 'sesamolja'),
      ('white and black sesame seeds', 'sesame seeds'),
      ('broccoli florets', 'broccoli'),
      ('red pepper flakes', 'chiliflakes'),
      ('crushed red pepper flakes', 'chiliflakes'),
      ('fish sauce (nam pla)', 'fisksås'),
      ('1 tsk krusmynta', '1 tsk mynta'),
      ('250 g rimmat bogfläsk', '250 g fläskbog'),
      ('stek av älg', 'älgstek'),
      ('chickpeas, drained and rinsed', 'chickpeas'),
      ('potatis, skuren i halvor', 'potatis'),
    ]) {
      expect(RegistryLine.forLookup(raw), expected, reason: raw);
    }
  });

  test('preparation text cannot consume the next food', () {
    expect(RegistryLine.forLookup('broccoli florets, milk'), 'broccoli, milk');
    expect(
      RegistryLine.forLookup('peas, rinsed in milk'),
      'peas, rinsed in milk',
    );
    expect(RegistryLine.forLookup('gelé'), 'gelé');
    expect(RegistryLine.forLookup('2 duck eggs'), '2 duck eggs');
    expect(RegistryLine.forLookup('2 eggs with milk'), '2 eggs with milk');
    expect(RegistryLine.forLookup('2 LARGE EGGS, milk'), '2 större ägg, milk');
    expect(RegistryLine.forLookup('bogfläsksås'), 'bogfläsksås');
  });

  test('only standalone headings can be skipped', () {
    expect(RegistryLine.isHeading(' Till såsen: '), isTrue);
    expect(RegistryLine.isHeading('For the sauce:'), isTrue);
    for (final line in [
      'Till såsen: mjölk',
      'Sås:',
      'Mjölk:',
      'For the sauce: peanuts',
    ]) {
      expect(RegistryLine.isHeading(line), isFalse, reason: line);
    }
  });
}
