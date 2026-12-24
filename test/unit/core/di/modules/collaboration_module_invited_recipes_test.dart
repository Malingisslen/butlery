/// The repository for invited recipes gets the gate from the same scope, and
/// the gate follows the registered flags.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/collaboration_module.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

void main() {
  tearDown(GetIt.instance.reset);

  test('both are registered in the user scope, following the flag', () async {
    final flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    GetIt.instance.registerSingleton<FeatureFlagService>(flags);
    final container = GetIt.asNewInstance();

    await CollaborationModule().configureUserScope(container);

    expect(container.isRegistered<InvitedRecipeRepository>(), isTrue);
    expect(container<RecipeInvitationsGate>().isOn, isTrue);
    when(() => flags.isEnabled(any())).thenReturn(false);
    expect(container<RecipeInvitationsGate>().isOn, isFalse);
  });
}
