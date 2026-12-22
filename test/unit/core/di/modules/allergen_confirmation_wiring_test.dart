/// BUT-2607: `TaggingModule` starts the confirmation service. Until it runs,
/// not even the user's own "free from" corrections count, so it must not wait
/// behind a start-up step that can fail.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/tagging_module.dart';
import 'package:butlery/services/tagging/allergen_confirmation_service.dart';
import 'package:butlery/services/tagging/tag_config_service.dart';

class _Confirmations extends Mock implements AllergenConfirmationService {}

class _TagConfig extends Mock implements TagConfigService {}

void main() {
  setUp(() => GetIt.instance.pushNewScope());
  tearDown(() => GetIt.instance.popScope());

  test('confirmations are read even when the tag config cannot load', () async {
    final confirmations = _Confirmations();
    final tagConfig = _TagConfig();
    when(confirmations.initialize).thenAnswer((_) async {});
    when(tagConfig.initialize).thenThrow(StateError('offline'));
    GetIt.instance
      ..registerSingleton<AllergenConfirmationService>(confirmations)
      ..registerSingleton<TagConfigService>(tagConfig);

    await expectLater(TaggingModule().initialize(), throwsA(anything));

    verify(confirmations.initialize).called(1);
  });
}
