/// Pins behaviours of the text-import view that a move onto shared
/// components must not change: the "does not look like a recipe" confirm
/// only lets the import through on the primary choice, the paste field
/// stops at 10000 characters, and a pasted link imports the way Smart import
/// does.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/heirloom_draft.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';
import 'package:butlery/services/import/heirloom_uploader.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/fran_sociala_medier_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

class _MockTextImportViewModel extends Mock implements TextImportViewModel {}

class _MockHeirloomUploader extends Mock implements HeirloomUploader {}

class _MockUserService extends Mock implements UserService {}

const _kTextKey = 'text_import_draft_v1';
const _notARecipe = 'hej';

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: child,
);

void main() {
  late _MockTextImportViewModel mockVm;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    SharedPreferences.setMockInitialValues(<String, Object>{});
    mockVm = _MockTextImportViewModel();
    when(() => mockVm.canParse).thenReturn(true);
    when(() => mockVm.error).thenReturn(null);
    when(() => mockVm.hasError).thenReturn(false);
    when(() => mockVm.inputText).thenReturn(_notARecipe);
    when(() => mockVm.isParsing).thenReturn(false);
    when(() => mockVm.parsedRecipe).thenReturn(null);
    when(() => mockVm.sourceUrl).thenReturn(null);
    when(() => mockVm.hasMultipleParsedRecipes).thenReturn(false);
    when(() => mockVm.updateInputText(any())).thenReturn(null);
    when(() => mockVm.parseText()).thenAnswer((_) async => false);
    TestServiceLocator.registerMock<TextImportViewModel>(mockVm);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('a pasted recipe the user already has', () {
    const text = 'Pannkakor\n3 dl mjöl\n6 dl mjölk\nVispa och stek.';
    late List<RouteSettings> pushed;
    late Recipe parsed;

    setUp(() {
      pushed = [];
      parsed = RecipeFactory.build(title: 'Pannkakor');
      when(() => mockVm.inputText).thenReturn(text);
      when(() => mockVm.parseText()).thenAnswer((_) async => true);
      when(() => mockVm.parsedRecipe).thenReturn(parsed);
      when(() => mockVm.relatedRecipeNames).thenReturn(const []);
      final userService = _MockUserService();
      when(
        () => userService.allergenPreferences,
      ).thenReturn(UserAllergenPreferences.defaults);
      TestServiceLocator.registerMock<UserService>(userService);
    });

    Future<AppLocalizations> fetch(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('sv'),
          home: const FranSocialaMedierView(),
          onGenerateRoute: (settings) {
            pushed.add(settings);
            return MaterialPageRoute<void>(builder: (_) => const SizedBox());
          },
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(FranSocialaMedierView)),
      );
      await tester.tap(find.text(l10n.importFetchRecipe));
      await tester.pumpAndSettle();
      return l10n;
    }

    void alreadyStored() {
      final service =
          TestServiceLocator.get<UnifiedRecipeService>()
              as MockUnifiedRecipeService;
      when(() => service.findByTitle('Pannkakor')).thenAnswer(
        (_) async => [RecipeFactory.build(id: 'stored', title: 'Pannkakor')],
      );
    }

    testWidgets('asks before the form, which opens only on a yes', (
      tester,
    ) async {
      alreadyStored();
      final l10n = await fetch(tester);

      expect(find.text(l10n.duplicateMergeSaveAsNew), findsOneWidget);
      expect(pushed, isEmpty);
      await tester.tap(find.text(l10n.duplicateMergeSaveAsNew));
      await tester.pumpAndSettle();

      expect(pushed.single.name, Routes.manualEntry);
    });

    testWidgets('replaced gets the scan the photo screen handed over', (
      tester,
    ) async {
      alreadyStored();
      final draft = HeirloomDraft(imageBytes: Uint8List.fromList([1, 2, 3]));
      TestServiceLocator.registerMock<HeirloomBridge>(
        HeirloomBridge()
          ..setDraft(draft)
          ..bindTo(parsed.id),
      );
      final uploader = _MockHeirloomUploader();
      registerFallbackValue(parsed);
      registerFallbackValue(draft);
      when(() => uploader.attachTo(any(), any())).thenAnswer(
        (call) async => (call.positionalArguments.first as Recipe).copyWith(
          description: 'med skannen',
        ),
      );
      TestServiceLocator.registerMock<HeirloomUploader>(uploader);
      final service =
          TestServiceLocator.get<UnifiedRecipeService>()
              as MockUnifiedRecipeService;
      when(() => service.updateRecipe(any())).thenAnswer((_) async => true);
      when(() => service.deleteSourceText(any())).thenAnswer((_) async => true);
      final l10n = await fetch(tester);

      await tester.tap(find.text(l10n.duplicateMergeReplaceWithNew));
      await tester.pumpAndSettle();

      final written =
          verify(() => service.updateRecipe(captureAny())).captured.single
              as Recipe;
      expect(written.id, 'stored');
      expect(written.description, 'med skannen');
      verify(() => uploader.attachTo(any(), draft)).called(1);
    });

    testWidgets('without a match the form opens with no question', (
      tester,
    ) async {
      final l10n = await fetch(tester);

      expect(find.text(l10n.duplicateMergeSaveAsNew), findsNothing);
      expect(pushed.single.name, Routes.manualEntry);
    });
  });

  group('Non-recipe confirm', () {
    late AppLocalizations l10n;

    Future<void> openConfirm(WidgetTester tester) async {
      await tester.pumpWidget(_wrap(const FranSocialaMedierView()));
      await tester.pumpAndSettle();
      l10n = AppLocalizations.of(
        tester.element(find.byType(FranSocialaMedierView)),
      );
      await tester.tap(find.text(l10n.importFetchRecipe));
      await tester.pumpAndSettle();
      expect(find.text(l10n.importNotRecipeTitle), findsOneWidget);
    }

    testWidgets('Avbryt backs out without parsing', (tester) async {
      await openConfirm(tester);

      await tester.tap(find.text(l10n.commonCancel));
      await tester.pumpAndSettle();

      expect(find.text(l10n.importNotRecipeTitle), findsNothing);
      verifyNever(() => mockVm.parseText());
    });

    testWidgets('the primary choice imports anyway', (tester) async {
      await openConfirm(tester);

      await tester.tap(find.text(l10n.importNotRecipeConfirm));
      await tester.pumpAndSettle();

      verify(() => mockVm.parseText()).called(1);
    });
  });

  testWidgets('the paste field stops at 10000 characters', (tester) async {
    await tester.pumpWidget(_wrap(const FranSocialaMedierView()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'a' * 10050);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_kTextKey)?.length, 10000);
  });

  testWidgets('a pasted social link goes to Smart import, not the text '
      'parser', (tester) async {
    const link = 'https://www.tiktok.com/@kock/video/7300000000000000000';
    when(() => mockVm.inputText).thenReturn(link);
    Object? pushedArgs;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const FranSocialaMedierView(),
        onGenerateRoute: (settings) {
          if (settings.name != Routes.smartImport) return null;
          pushedArgs = settings.arguments;
          return MaterialPageRoute<void>(builder: (_) => const SizedBox());
        },
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(FranSocialaMedierView)),
    );

    await tester.tap(find.text(l10n.importFetchRecipe));
    await tester.pumpAndSettle();

    verifyNever(() => mockVm.parseText());
    expect((pushedArgs as SmartImportRouteArgs?)?.url, link);
  });

  testWidgets('a text that needs AI asks, and a yes reads it again', (
    tester,
  ) async {
    const text = 'Pannkakor\n3 dl mjöl\n6 dl mjölk\nVispa och stek.';
    AiNotRead? reason;
    when(() => mockVm.inputText).thenReturn(text);
    when(() => mockVm.aiNotRead).thenAnswer((_) => reason);
    when(() => mockVm.parseText()).thenAnswer((_) async {
      reason = AiNotRead.consentMissing;
      return false;
    });
    when(() => mockVm.readWithAi()).thenAnswer((_) async {
      reason = null;
      return false;
    });
    await tester.pumpWidget(_wrap(const FranSocialaMedierView()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hämta receptet'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ja, läs texten'));
    await tester.pumpAndSettle();

    verify(() => mockVm.readWithAi()).called(1);
    verifyNever(() => mockVm.goOnWithoutAi());
    expect(find.text('Vill du att AI läser texten?'), findsNothing);
  });

  testWidgets('a shared text asks on arrival, and a no keeps what the rules '
      'read', (tester) async {
    AiNotRead? reason;
    when(
      () => mockVm.updateTextAndSource(
        any(),
        sourceUrl: any(named: 'sourceUrl'),
      ),
    ).thenReturn(null);
    when(() => mockVm.aiNotRead).thenAnswer((_) => reason);
    when(() => mockVm.parseText()).thenAnswer((_) async {
      reason = AiNotRead.consentMissing;
      return false;
    });
    when(() => mockVm.goOnWithoutAi()).thenAnswer((_) {
      reason = null;
      return true;
    });
    await tester.pumpWidget(
      _wrap(
        FranSocialaMedierView.fromRouteArguments(
          const SharedTextImportArgs(
            'Pannkakor och mjölk',
            sourceUrl: 'https://exempel.se/r',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Vill du att AI läser texten?'), findsOneWidget);

    await tester.tap(find.text('Nej tack'));
    await tester.pumpAndSettle();

    verify(() => mockVm.goOnWithoutAi()).called(1);
    verifyNever(() => mockVm.readWithAi());
  });

  testWidgets(
    'a shared recipe text keeps the link it came with as its source',
    (tester) async {
      const text = 'Pannkakor\n3 dl mjöl\n6 dl mjölk\nVispa och stek.';
      const link = 'https://www.ica.se/recept/pannkakor-1/';
      when(
        () => mockVm.updateTextAndSource(
          any(),
          sourceUrl: any(named: 'sourceUrl'),
        ),
      ).thenReturn(null);

      await tester.pumpWidget(
        _wrap(
          FranSocialaMedierView.fromRouteArguments(
            const SharedTextImportArgs(text, sourceUrl: link),
          ),
        ),
      );
      await tester.pumpAndSettle();

      verify(() => mockVm.updateTextAndSource(text, sourceUrl: link)).called(1);
      verify(() => mockVm.parseText()).called(1);
    },
  );
}
