/// BUT-2483: the app and `submitFoodCorrection` hold the same lists. A key
/// only the app has is refused by the server in silence, and a halal or kosher
/// key on either side would let a correction that can say something about the
/// sender's religion through.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/tagging/food_correction_sender.dart';

const _server = 'functions/src/analytics/food-corrections.ts';

Set<String> _serverList(String source, String name) {
  final list = RegExp(
    'export const $name = \\[(.*?)\\] as const;',
    dotAll: true,
  ).firstMatch(source);
  expect(list, isNotNull, reason: '$name not found in $_server');
  final values = [
    for (final m in RegExp('"([^"]*)"').allMatches(list![1]!)) m[1]!,
  ];
  expect(values, isNotEmpty, reason: name);
  return values.toSet();
}

void main() {
  final source = File(_server).readAsStringSync();

  test('the server takes exactly the allergens the app sends', () {
    expect(
      _serverList(source, 'CORRECTABLE_ALLERGENS'),
      FoodCorrectionSender.allergensSent.toSet(),
    );
  });

  test('the server takes exactly the diets the app sends', () {
    expect(
      _serverList(source, 'CORRECTABLE_DIETS'),
      FoodCorrectionSender.dietsSent.toSet(),
    );
  });

  test('halal, kosher and AIP are on neither side', () {
    final either = {
      ..._serverList(source, 'CORRECTABLE_ALLERGENS'),
      ..._serverList(source, 'CORRECTABLE_DIETS'),
      ...FoodCorrectionSender.allergensSent,
      ...FoodCorrectionSender.dietsSent,
    };
    for (final diet in ['halalanpassad', 'kosheranpassad', 'aip-vänlig']) {
      expect(either, isNot(contains(diet)));
    }
  });

  test('the callable the app calls is the one the server exports', () {
    final exported = RegExp(
      r'export \{([^}]*)\} from "\./analytics/food-corrections";',
    ).firstMatch(File('functions/src/index.ts').readAsStringSync());
    expect(exported, isNotNull);
    expect(
      exported![1]!.split(',').map((n) => n.trim()),
      contains(FoodCorrectionSender.callableName),
    );
    expect(
      source,
      contains('export const ${FoodCorrectionSender.callableName} = onCall('),
    );
  });
}
