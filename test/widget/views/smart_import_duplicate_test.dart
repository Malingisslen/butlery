/// BUT-2552: the Smart import routes that reach a recipe without the plain
/// link import (by hand, and "without AI" after a quota stop) ask about a
/// duplicate too.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:butlery/widgets/import/assisted_import_dialog.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';

class _MockImportManager extends Mock implements ImportManager {}

class _MockUserService extends Mock implements UserService {}

final _sv = AppLocalizationsSv();

const _link = 'https://www.ica.se/recept/pannkakor-1/';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockImportManager importManager;
  late MockUnifiedRecipeService recipeService;
  late List<RouteSettings> pushed;
  late Recipe imported;

  setUpAll(() {
    registerFallbackValue(RecipeFactory.build());
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': ''};
          }
          return null;
        });
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    importManager = _MockImportManager();
    TestServiceLocator.registerMock<ImportManager>(importManager);
    final userService = _MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    TestServiceLocator.registerMock<UserService>(userService);
    recipeService =
        TestServiceLocator.get<UnifiedRecipeService>()
            as MockUnifiedRecipeService;
    imported = RecipeFactory.build(title: 'Pannkakor');
    pushed = [];
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await TestServiceLocator.reset();
    production.ServiceLocator.reset();
  });

  void alreadyStored() {
    when(() => recipeService.findByTitle('Pannkakor')).thenAnswer(
      (_) async => [RecipeFactory.build(id: 'stored', title: 'Pannkakor')],
    );
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialText: _link),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('editor')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> dismissSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
  }

  group('a recipe finished by hand', () {
    // The wizard has its own tests; closing it with a recipe is all the view
    // sees of it.
    Future<void> finishByHand(WidgetTester tester) async {
      when(
        () => importManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.assistance(
          extractedText: '3 ägg\nStek.',
          sourceUrl: _link,
        ),
      );
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
      await tester.pumpAndSettle();
      Navigator.of(
        tester.element(find.byType(AssistedImportDialog)),
      ).pop(imported);
      await tester.pumpAndSettle();
    }

    testWidgets('is not saved when the duplicate question is dismissed', (
      tester,
    ) async {
      alreadyStored();
      await finishByHand(tester);

      expect(find.text(_sv.duplicateMergeSaveAsNew), findsOneWidget);
      await dismissSheet(tester);

      verifyNever(() => importManager.saveImportedRecipe(any()));
      expect(pushed, isEmpty);
    });

    testWidgets('a refused save retried does not ask again', (tester) async {
      alreadyStored();
      when(
        () => importManager.saveImportedRecipe(any()),
      ).thenAnswer((_) async => ImportManagerResult.failure('nej'));
      await finishByHand(tester);

      await tester.tap(find.text(_sv.duplicateMergeSaveAsNew));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_sv.commonRetry));
      await tester.pumpAndSettle();

      expect(find.text(_sv.duplicateMergeSaveAsNew), findsNothing);
      verify(() => importManager.saveImportedRecipe(any())).called(2);
    });
  });

  group('"without AI" after a quota stop', () {
    setUp(() {
      when(
        () => importManager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.rateLimit(
          const RateLimitDenied(
            message: 'llm daily',
            retryAfter: Duration(hours: 3),
            limitType: LimitType.llmDaily,
            suggestedAction: FallbackAction.skipLlm,
          ),
        ),
      );
      when(
        () => importManager.autoImport(
          any(),
          options: {'skipLlm': true},
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => ImportManagerResult.success(imported));
    });

    Future<void> importWithoutAi(WidgetTester tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_sv.dialogImportWithoutAi));
      await tester.pumpAndSettle();
    }

    testWidgets('asks before the editor opens', (tester) async {
      alreadyStored();
      await importWithoutAi(tester);

      expect(find.text(_sv.duplicateMergeSaveAsNew), findsOneWidget);
      expect(pushed, isEmpty);
      await dismissSheet(tester);
      expect(pushed, isEmpty);
    });

    testWidgets('without a match opens the editor', (tester) async {
      await importWithoutAi(tester);

      expect(pushed.single.name, Routes.manualEntry);
    });
  });
}
