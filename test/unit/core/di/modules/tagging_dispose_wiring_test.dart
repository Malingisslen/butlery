/// BUT-2718: the user scope's TaggingService must be disposed with the scope,
/// or its ingredient lookup keeps listening after sign-out.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/tagging_module.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../test_support/base_unit_test.dart';

class _Lookup extends Mock implements IngredientLookupService {}

class _UserIngredients extends Mock implements UserIngredientRepository {}

void main() {
  setUp(() => BaseUnitTest.setupUnitWithProductionLocator());

  tearDown(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  test('dropping the scope disposes the ingredient lookup', () async {
    final module = GetIt.asNewInstance();
    await TaggingModule().configureUserScope(module);
    module.allowReassignment = true;
    final lookup = _Lookup();
    when(lookup.dispose).thenAnswer((_) async {});
    module.registerSingleton<IngredientLookupService>(lookup);
    module.registerSingleton<UserIngredientRepository>(_UserIngredients());
    module<TaggingService>();

    await module.reset();

    verify(lookup.dispose).called(1);
  });
}
