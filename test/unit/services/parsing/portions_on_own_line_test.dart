import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/parsing/yield_portions.dart';

const _story = 'Grytan innehåller halloumi men den kan bytas ut mot kyckling. ';

void main() {
  test('a story that says what the dish is enough for states the servings', () {
    expect(portionsOnOwnLine(['${_story}Den räcker till 3 – 4 portioner.']), 3);
  });

  test('a line of its own goes before the story', () {
    expect(
      portionsOnOwnLine([
        '${_story}Den räcker till 3 portioner.',
        'Portioner: 6',
      ]),
      6,
    );
  });

  test('people in a story are no servings', () {
    expect(
      portionsOnOwnLine([
        '${_story}Vi var 2 personer hemma den kvällen.',
        '${_story}Såsen räcker till 2 portioner till.',
      ]),
      isNull,
    );
  });
}
