/// The repository for invited recipes gets the gate from the same scope, and
/// in this build the gate is off whatever Remote Config says.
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

  test('both are registered in the user scope, and off', () async {
    final flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    GetIt.instance.registerSingleton<FeatureFlagService>(flags);
    final container = GetIt.asNewInstance();

    await CollaborationModule().configureUserScope(container);

    expect(container.isRegistered<InvitedRecipeRepository>(), isTrue);
    expect(container<RecipeInvitationsGate>().isOn, isFalse);
  });
}
