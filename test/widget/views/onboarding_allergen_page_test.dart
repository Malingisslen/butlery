import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/onboarding/onboarding_allergen_page.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

Widget _testApp({required OnboardingViewModel viewModel}) {
  return ChangeNotifierProvider<OnboardingViewModel>.value(
    value: viewModel,
    child: createLocalizedTestApp(child: const OnboardingAllergenPage()),
  );
}

Future<void> agree(WidgetTester tester) async {
  final context = tester.element(find.byType(OnboardingAllergenPage));
  await tester.tap(find.text(context.l10n.ownAllergenConsentAgree));
  await tester.pumpAndSettle();
  expect(find.text(context.l10n.allergenUsuallyRule), findsOneWidget);
  await tester.tap(find.text(context.l10n.allergenUsuallyUnderstood));
  await tester.pumpAndSettle();
}

void main() {
  group('OnboardingAllergenPage', () {
    late OnboardingViewModel viewModel;

    setUp(() {
      viewModel = OnboardingViewModel();
    });

    tearDown(() {
      viewModel.dispose();
    });

    testWidgets('offers every allergen Settings offers as a label at once, '
        'with nothing hidden behind a toggle', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_testApp(viewModel: viewModel));
      await tester.pumpAndSettle();

      final expected =
          AllergenPreferenceOptions.primaryAllergenKeys.length +
          AllergenPreferenceOptions.extendedAllergenKeys.length;
      expect(find.byType(ButleryChoiceChip), findsNWidgets(expected));
      final context = tester.element(find.byType(OnboardingAllergenPage));
      expect(
        find.text(context.l10n.onboardingAllergenCrustacean),
        findsOneWidget,
      );
      expect(find.text(context.l10n.onboardingAllergenMollusc), findsOneWidget);
    });

    testWidgets('no row about the choice shows before something is picked', (
      tester,
    ) async {
      await tester.pumpWidget(_testApp(viewModel: viewModel));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(OnboardingAllergenPage));

      expect(
        find.textContaining(context.l10n.onboardingAllergenSelectedCount(1)),
        findsNothing,
      );
      expect(viewModel.selectedAllergens, isEmpty);
    });

    testWidgets('tapping a label picks it, names it in the "N valda" row, and '
        'tapping again clears it', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_testApp(viewModel: viewModel));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(OnboardingAllergenPage));
      final chip = find.byKey(const ValueKey('onboarding.allergen.gluten'));

      await tester.tap(chip);
      await tester.pumpAndSettle();
      await agree(tester);
      expect(viewModel.isAllergenSelected('gluten'), isTrue);
      expect(
        find.textContaining(
          '${context.l10n.onboardingAllergenSelectedCount(1)}: '
          '${context.l10n.onboardingAllergenGluten}',
          findRichText: true,
        ),
        findsOneWidget,
      );

      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(viewModel.isAllergenSelected('gluten'), isFalse);
      expect(
        find.textContaining(
          context.l10n.onboardingAllergenSelectedCount(1),
          findRichText: true,
        ),
        findsNothing,
      );
    });

    testWidgets('picking every label selects exactly the Settings list', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      viewModel.grantAllergenConsent();
      await tester.pumpWidget(_testApp(viewModel: viewModel));
      await tester.pumpAndSettle();

      final chips = find.byType(ButleryChoiceChip);
      final count = tester.widgetList(chips).length;
      for (var i = 0; i < count; i++) {
        await tester.tap(chips.at(i));
        await tester.pumpAndSettle();
      }

      expect(
        viewModel.selectedAllergens,
        AllergenPreferenceOptions.allergens.keys.toSet(),
      );
    });

    testWidgets('a label is a selectable chip that follows the choice', (
      tester,
    ) async {
      await tester.pumpWidget(_testApp(viewModel: viewModel));
      await tester.pumpAndSettle();
      final chip = find.descendant(
        of: find.byKey(const ValueKey('onboarding.allergen.gluten')),
        matching: find.byType(ChoiceChip),
      );

      expect(tester.widget<ChoiceChip>(chip).selected, isFalse);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      await agree(tester);
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    });

    testWidgets('the first tap asks, "Inte nu" leaves it unticked, and after '
        'agreeing the next tap does not ask', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_testApp(viewModel: viewModel));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(OnboardingAllergenPage));
      final title = context.l10n.ownAllergenConsentTitle;
      final gluten = find.byKey(const ValueKey('onboarding.allergen.gluten'));

      await tester.tap(gluten);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.text(context.l10n.ownAllergenConsentNotNow));
      await tester.pumpAndSettle();
      expect(viewModel.selectedAllergens, isEmpty);
      expect(viewModel.hasAllergenConsent, isFalse);
      expect(find.text(context.l10n.allergenUsuallyRule), findsNothing);

      await tester.tap(gluten);
      await tester.pumpAndSettle();
      await agree(tester);
      expect(viewModel.selectedAllergens, {'gluten'});

      await tester.tap(
        find.byKey(const ValueKey('onboarding.allergen.ägg')),
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(find.text(context.l10n.allergenUsuallyRule), findsNothing);
      expect(viewModel.selectedAllergens, {'gluten', 'ägg'});
    });
  });
}
