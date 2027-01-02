/// A link pasted into Smart import that imports cleanly opens in the recipe
/// editor for review.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart'
    show ImportErrorCode;
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:butlery/widgets/import/youtube_logo_link.dart';

import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/mocks/production_mocks.dart' show MockConsentService;

class _MockImportManager extends Mock implements ImportManager {}

class _MockUserService extends Mock implements UserService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const link = 'https://www.ica.se/recept/pannkakor-1/';
  late _MockImportManager importManager;
  late List<RouteSettings> pushed;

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
    prod_locator.ServiceLocator.initialize(DIContainer());
    importManager = _MockImportManager();
    TestServiceLocator.registerMock<ImportManager>(importManager);
    final userService = _MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    TestServiceLocator.registerMock<UserService>(userService);
    pushed = [];
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await TestServiceLocator.reset();
    prod_locator.ServiceLocator.reset();
  });

  testWidgets('paste URL → fetch+parse → the recipe opens in the editor', (
    tester,
  ) async {
    final recipe = Recipe(
      core: RecipeCore(
        id: '',
        title: 'Pannkakor',
        description: '',
        ingredients: const ['3 dl vetemjöl', '6 dl mjölk', '3 ägg'],
        instructions: const ['Vispa ihop.', 'Stek.'],
        mealType: 'Middag',
        sourceUrl: link,
      ),
      type: RecipeType.personal,
    );
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) async => ImportManagerResult.success(recipe));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialText: link),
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

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pumpAndSettle();

    verify(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).called(1);
    final editor = pushed.single;
    expect(editor.name, Routes.manualEntry);
    final args = editor.arguments! as Map<String, Object?>;
    expect(args['initialRecipe'], same(recipe));
    expect(
      args[ManualEntryRoute.importedWithoutIngredientsKey],
      isFalse,
    );
    expect(find.text('editor'), findsOneWidget);
  });

  // BUT-2285: an import that found no ingredient lines tells the form so, and
  // the form explains the empty list instead of only greying out save.
  testWidgets('an import with only blank ingredient lines flags the editor', (
    tester,
  ) async {
    final recipe = Recipe(
      core: RecipeCore(
        id: '',
        title: 'Pannkakor',
        description: '',
        ingredients: const ['  '],
        instructions: const ['Vispa ihop.'],
        mealType: 'Middag',
        sourceUrl: link,
      ),
      type: RecipeType.personal,
    );
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) async => ImportManagerResult.success(recipe));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialText: link),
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

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pumpAndSettle();

    final editor = pushed.single;
    expect(editor.name, Routes.manualEntry);
    final args = editor.arguments! as Map<String, Object?>;
    expect(args[ManualEntryRoute.importedWithoutIngredientsKey], isTrue);
  });

  testWidgets('a video without text offers photo import and goes there', (
    tester,
  ) async {
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer(
      (_) async => ImportManagerResult.assistance(
        extractedText: '',
        sourceUrl: link,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialText: link),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('photo import')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pumpAndSettle();

    expect(find.text('Inget recept att läsa'), findsOneWidget);

    await tester.tap(find.text('Fotoimport'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, Routes.photoImport);
    expect(pushed.single.arguments, isA<PhotoContinuesImportRouteArgs>());
    expect(find.text('photo import'), findsOneWidget);
  });

  testWidgets('Avbryt while the link is read goes back to the link', (
    tester,
  ) async {
    final hang = Completer<ImportManagerResult>();
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) => hang.future);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialText: link),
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

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pump();

    final cancel = find.byKey(const ValueKey('import-progress-cancel'));
    expect(cancel, findsOneWidget);

    await tester.tap(cancel);
    await tester.pump();
    expect(cancel, findsNothing);
    expect(find.text(link), findsOneWidget);

    hang.complete(
      ImportManagerResult.success(
        Recipe(
          core: RecipeCore(
            id: '',
            title: 'Pannkakor',
            description: '',
            ingredients: const ['3 ägg'],
            instructions: const ['Stek.'],
            mealType: 'Middag',
            sourceUrl: link,
          ),
          type: RecipeType.personal,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(pushed, isEmpty);
    expect(find.text('editor'), findsNothing);
  });

  // BUT-2808: the page gave no recipe, so the help lies over the box first.
  for (final (tier, then) in [
    ('PageLines', 'opens the recipe'),
    (
      'HtmlTextParse',
      'with only the app\'s own reading opens that and says so',
    ),
    (null, 'that finds none is told'),
  ]) {
    testWidgets('"Läs med AI" under the help for a page without a recipe asks, '
        'and a yes $then', (tester) async {
      final found = tier != null;
      final consent = MockConsentService();
      when(
        () => consent.grantPurpose(ConsentPurpose.aiProcessing),
      ).thenAnswer((_) async => true);
      TestServiceLocator.registerMock<ConsentService>(consent);
      final recipe = Recipe(
        core: RecipeCore(
          id: '',
          title: 'Pannkakor',
          description: '',
          ingredients: const ['3 ägg'],
          instructions: const ['Stek.'],
          mealType: 'Middag',
          sourceUrl: link,
        ),
        type: RecipeType.personal,
      );
      var fetches = 0;
      when(
        () => importManager.autoImport(
          link,
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async {
        fetches++;
        return fetches > 1 && found
            ? ImportManagerResult.success(
                recipe,
                metadata: {'successfulTier': tier},
              )
            : ImportManagerResult.assistance(
                extractedText: '',
                sourceUrl: link,
                metadata: {if (fetches == 1) 'aiCouldRead': true},
              );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('sv'),
          home: const SmartImportView(initialText: link),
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
      await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
      await tester.pumpAndSettle();

      expect(find.text('Inget recept att läsa'), findsOneWidget);
      expect(find.text('Vill du att AI läser texten?'), findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('Inget recept att läsa'), findsNothing);

      final button = find.byKey(const ValueKey('import-read-with-ai'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nej tack'));
      await tester.pumpAndSettle();
      expect(fetches, 1);
      verifyNever(() => consent.grantPurpose(ConsentPurpose.aiProcessing));
      expect(find.text('Vill du att AI läser texten?'), findsNothing);

      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ja, läs texten'));
      await tester.pumpAndSettle();

      expect(fetches, 2);
      verify(
        () => consent.grantPurpose(ConsentPurpose.aiProcessing),
      ).called(1);
      expect(find.text('Inget recept att läsa'), findsNothing);
      if (found) {
        expect(pushed.single.name, Routes.manualEntry);
        expect(
          (pushed.single.arguments! as Map<String, Object?>)['initialRecipe'],
          same(recipe),
        );
        expect(
          find.textContaining('AI kunde inte läsa ut receptet'),
          tier == 'PageLines' ? findsNothing : findsOneWidget,
        );
      } else {
        expect(pushed, isEmpty);
        expect(
          find.textContaining('AI kunde inte läsa ut receptet'),
          findsOneWidget,
        );
        expect(button, findsNothing);
      }
    });
  }

  group('a YouTube link', () {
    const video = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';

    Future<void> importAnswering(
      WidgetTester tester,
      ImportManagerResult answer,
    ) async {
      when(
        () => importManager.autoImport(
          video,
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => answer);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('sv'),
          home: const SmartImportView(initialText: video),
          onGenerateRoute: (settings) {
            pushed.add(settings);
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => const Scaffold(body: Text('photo import')),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
      await tester.pumpAndSettle();
    }

    testWidgets('without a recipe in its text shows how to take a screenshot, '
        'and goes to the photo import with the video', (tester) async {
      await importAnswering(
        tester,
        ImportManagerResult.assistance(
          extractedText: '',
          sourceUrl: video,
          metadata: const {'needsScreenshot': true},
        ),
      );

      expect(find.text('Receptet står inte under videon'), findsOneWidget);
      expect(find.text('Inget recept att läsa'), findsNothing);
      expect(find.byType(YouTubeLogoLink), findsOneWidget);
      expect(AwaitedScreenshot.videoUrl, video);

      await tester.tap(find.byKey(const ValueKey('youtube-pick-screenshot')));
      await tester.pumpAndSettle();

      expect(pushed.single.name, Routes.photoImport);
      expect(
        (pushed.single.arguments! as PhotoContinuesImportRouteArgs).sourceUrl,
        video,
      );
      expect(AwaitedScreenshot.videoUrl, isNull);
    });

    ImportManagerResult notRead(AiNotRead reason) =>
        ImportManagerResult.assistance(
          extractedText: '',
          sourceUrl: video,
          metadata: {'needsScreenshot': true, ...reason.asMetadata},
        );

    testWidgets('whose text needs AI asks first, and a no goes on without', (
      tester,
    ) async {
      await importAnswering(tester, notRead(AiNotRead.consentMissing));

      expect(find.text('Vill du att AI läser texten?'), findsOneWidget);
      expect(find.text('Receptet står inte under videon'), findsNothing);

      await tester.tap(find.text('Nej tack'));
      await tester.pumpAndSettle();

      expect(find.text('Receptet står inte under videon'), findsOneWidget);
      verify(
        () => importManager.autoImport(
          video,
          onProgress: any(named: 'onProgress'),
        ),
      ).called(1);
    });

    testWidgets('AI could not read is tried again on "Försök igen"', (
      tester,
    ) async {
      await importAnswering(tester, notRead(AiNotRead.unavailable));
      expect(find.text('AI:n svarar inte just nu'), findsOneWidget);

      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      verify(
        () => importManager.autoImport(
          video,
          onProgress: any(named: 'onProgress'),
        ),
      ).called(2);
      expect(find.text('AI:n svarar inte just nu'), findsOneWidget);
    });

    testWidgets('says when the AI quota is used up, and goes on', (
      tester,
    ) async {
      await importAnswering(tester, notRead(AiNotRead.quotaUsed));
      expect(find.text('Försök igen'), findsNothing);

      await tester.tap(find.text('Fortsätt utan AI'));
      await tester.pumpAndSettle();

      expect(find.text('Receptet står inte under videon'), findsOneWidget);
    });

    testWidgets('to a missing or private video says so', (tester) async {
      await importAnswering(
        tester,
        ImportManagerResult.failure(
          'x',
          errorCode: ImportErrorCode.videoNotFound,
        ),
      );

      expect(find.text('Videon går inte att öppna'), findsOneWidget);
      expect(find.text('Videon gick inte att hämta'), findsNothing);
      expect(find.text('Välj skärmbild'), findsNothing);
      expect(find.byKey(const ValueKey('test-smart-import-url')), findsNothing);
    });

    testWidgets('offers a screenshot with the source when unavailable', (
      tester,
    ) async {
      await importAnswering(
        tester,
        ImportManagerResult.failure(
          'x',
          errorCode: ImportErrorCode.youtubeUnavailable,
        ),
      );
      await tester.ensureVisible(find.text('Välj skärmbild'));
      await tester.tap(find.text('Välj skärmbild'));
      await tester.pumpAndSettle();
      expect(pushed.single.name, Routes.photoImport);
      expect(
        (pushed.single.arguments! as PhotoContinuesImportRouteArgs).sourceUrl,
        video,
      );
    });

    testWidgets('that could not be fetched can be tried again', (tester) async {
      await importAnswering(
        tester,
        ImportManagerResult.failure(
          'x',
          errorCode: ImportErrorCode.youtubeUnavailable,
        ),
      );
      expect(find.text('Videon gick inte att hämta'), findsOneWidget);

      when(
        () => importManager.autoImport(
          video,
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.failure(
          'x',
          errorCode: ImportErrorCode.videoNotFound,
        ),
      );
      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      expect(find.text('Videon går inte att öppna'), findsOneWidget);
    });
  });
}
