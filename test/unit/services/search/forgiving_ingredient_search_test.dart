import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/search/forgiving_ingredient_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepository extends Mock implements IngredientRepository {}

IngredientData _ingredient(String swedish) => IngredientData(
  id: swedish,
  swedish: swedish,
  english: swedish,
  group: 'other',
  properties: const {},
);

void main() {
  late _MockRepository repository;
  final kyckling = _ingredient('kyckling');
  final kanel = _ingredient('kanel');

  setUp(() {
    repository = _MockRepository();
    when(
      () => repository.getAll(),
    ).thenAnswer((_) async => [kanel, kyckling]);
  });

  Future<List<IngredientData>> suggest(List<IngredientData> hits) {
    when(
      () => repository.searchIngredients('kycklnig', limit: 10),
    ).thenAnswer((_) async => hits);
    return repository.suggestIngredients('kycklnig', limit: 10);
  }

  test('nothing as typed gives the near name', () async {
    expect(await suggest([]), [kyckling]);
  });

  test('a hit as typed gives only the hit', () async {
    expect(await suggest([kanel]), [kanel]);
  });
}
