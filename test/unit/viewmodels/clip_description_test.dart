import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/viewmodels/recipe_form/clip_description.dart';

void main() {
  test('a text that fits is left alone', () {
    expect(clipDescription('x' * 500), 'x' * 500);
  });

  test('cuts after the last whole sentence that fits', () {
    final first = '${'a' * 400}.';
    expect(clipDescription('$first ${'b' * 200}.'), first);
    final exact = '${'a' * 499}.';
    expect(clipDescription('$exact Mer text.'), exact);
  });

  test('without a late enough sentence end it cuts after a whole word', () {
    final out = clipDescription('Hej. ${'ord ' * 200}');
    expect(out.length, lessThanOrEqualTo(500));
    expect(out, endsWith('ord…'));
  });

  test('one unbroken word still fits', () {
    expect(clipDescription('a' * 600).length, 500);
  });
}
