/// BUT-2607: the recipe page stores the yes to someone else's "free from"
/// through its view model, and says so when it could not be stored.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';

import '../../infrastructure/helpers/correction_reader.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import 'recipe_about_harness.dart';

class _ViewModel extends Mock implements RecipeDetailViewModel {}

class _UserService extends Mock implements UserService {}

void main() {
  final sv = AppLocalizationsSv();

  Future<_ViewModel> confirm(
    WidgetTester tester, {
    required bool stored,
  }) async {
    final recipe = aboutRecipe(
      tagResult: tagsOf({'gluten': TriState.contains, 'mjölk': TriState.free}),
      overrides: const TagOverrides(
        allergenOverrides: {'gluten': TriState.free},
      ),
    ).correctedBy('owner');
    readRecipesAs('member');
    final viewModel = _ViewModel();
    when(
      () => viewModel.setAllergenConfirmed('gluten', confirmed: true),
    ).thenAnswer((_) async => stored);
    final userService = _UserService();
    when(() => userService.allergenPreferences).thenReturn(tracking);

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<UserService>.value(
          value: userService,
          child: SingleChildScrollView(
            child: RecipeDetailSharedWidgets.buildAboutSection(
              recipe: recipe,
              viewModel: viewModel,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openAbout(tester);
    await tester.ensureVisible(find.text(sv.allergenCorrectionConfirm));
    await tester.tap(find.text(sv.allergenCorrectionConfirm));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return viewModel;
  }

  testWidgets('a stored yes says nothing more', (tester) async {
    final viewModel = await confirm(tester, stored: true);

    verify(
      () => viewModel.setAllergenConfirmed('gluten', confirmed: true),
    ).called(1);
    expect(find.textContaining(sv.commonErrorOccurred), findsNothing);
  });

  testWidgets('a yes that could not be stored is said to have failed', (
    tester,
  ) async {
    await confirm(tester, stored: false);

    expect(find.textContaining(sv.commonErrorOccurred), findsOneWidget);
  });
}
