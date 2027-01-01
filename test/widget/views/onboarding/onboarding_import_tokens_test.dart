import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
// BUT-2183 5n: the onboarding import page leaves the old opacity steps. The
// imported-recipe notice is the mode's success surface tint with no border and
// an onSuccessContainer glyph; the glyph tile of the photo-import option sits
// on the raised card, so it is the base surface. Each test runs in both modes
// and asserts fills, borders and glyph colours.

import 'dart:async';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/widgets/import/import_progress_widget.dart';
import 'package:butlery/widgets/import/assisted_import_dialog.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/bootstrap/handlers/deep_link_handler.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart'
    show ImportErrorCode;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/onboarding/onboarding_import_page.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../../infrastructure/factories/linked_recipe_answer.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockImportManager extends Mock implements ImportManager {}

class _OfflineConnectivity extends ChangeNotifier
    implements ConnectivityMonitoringService {
  @override
  bool get isConnectedToInternet => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Consent extends Fake implements ConsentService {
  ConsentPurpose? granted;

  /// The phone still holds a yes; the server, which refused, does not
  /// (BUT-2650). The new yes has to be recorded all the same.
  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => true;

  @override
  Future<bool> grantPurpose(ConsentPurpose purpose) async {
    granted = purpose;
    return true;
  }
}

Future<void> _pump(
  WidgetTester tester,
  ThemeData theme, {
  List<String?>? routes,
  List<Object?>? arguments,
}) async {
  tester.view.physicalSize = const Size(420, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  // The test font is wider than the production one, so rows overflow the
  // viewport; these tests read colours, not layout.
  final originalHandler = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('overflowed')) return;
    originalHandler?.call(details);
  };
  addTearDown(() => FlutterError.onError = originalHandler);

  // The clipboard answers empty, so the page proposes no link.
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.getData') {
      return <String, dynamic>{'text': ''};
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );

  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // A success pushes the recipe editor; an empty page stands in for it.
      onGenerateRoute: (settings) {
        routes?.add(settings.name);
        arguments?.add(settings.arguments);
        return MaterialPageRoute<void>(builder: (_) => const SizedBox());
      },
      home: const Scaffold(body: OnboardingImportPage()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

BoxDecoration _boxAbove(WidgetTester tester, Finder of) =>
    tester
            .widget<Container>(
              find
                  .ancestor(
                    of: of,
                    matching: find.byWidgetPredicate(
                      (w) =>
                          w is Container &&
                          w.decoration is BoxDecoration &&
                          (w.decoration! as BoxDecoration).color != null,
                      skipOffstage: false,
                    ),
                  )
                  .first,
            )
            .decoration!
        as BoxDecoration;

Color? _glyphColor(WidgetTester tester, IconData icon) =>
    tester.widget<Icon>(find.byIcon(icon, skipOffstage: false).first).color;

void main() {
  late _MockImportManager manager;
  late MockUnifiedRecipeService recipes;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    manager = _MockImportManager();
    GetIt.instance.registerSingleton<ImportManager>(manager);
    // Every successful import asks whether the user already has the recipe.
    recipes = MockUnifiedRecipeService();
    when(() => recipes.findBySourceUrl(any())).thenAnswer((_) async => []);
    when(() => recipes.findByTitle(any())).thenAnswer((_) async => []);
    GetIt.instance.registerSingleton<UnifiedRecipeService>(recipes);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  for (final (mode, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    final cs = theme.colorScheme;
    final modeColors = ModeColors.of(theme.brightness);

    group('onboarding import page, $mode', () {
      Future<void> start(
        WidgetTester tester,
        String link,
        Future<ImportManagerResult> reply, {
        List<String?>? routes,
        List<Object?>? arguments,
      }) async {
        when(
          () => manager.autoImport(
            any(),
            onProgress: any(named: 'onProgress'),
            aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
          ),
        ).thenAnswer((_) => reply);
        await _pump(tester, theme, routes: routes, arguments: arguments);
        await tester.enterText(find.byType(TextField), link);
        await tester.pump();
        await tester.tap(find.byType(OutlinedButton).first);
        await tester.pump();
      }

      for (final (url, key, unavailable) in [
        ('https://www.instagram.com/p/abc/', 'post-pick-screenshot', false),
        (
          'https://www.tiktok.com/@chef/video/7361511123456789012',
          'post-pick-screenshot',
          false,
        ),
        (
          'https://www.youtube.com/watch?v=abcdefghijk',
          'youtube-pick-screenshot',
          false,
        ),
        (
          'https://www.youtube.com/watch?v=abcdefghijk',
          'youtube-unavailable',
          true,
        ),
      ]) {
        testWidgets(
          'a screenshot keeps $url ($key) and returns to the wizard',
          (
            tester,
          ) async {
            final routes = <String?>[];
            final arguments = <Object?>[];
            await start(
              tester,
              url,
              Future.value(
                unavailable
                    ? ImportManagerResult.failure(
                        'unavailable',
                        errorCode: ImportErrorCode.youtubeUnavailable,
                      )
                    : ImportManagerResult.assistance(
                        extractedText: '',
                        sourceUrl: url,
                        metadata: const {'needsScreenshot': true},
                      ),
              ),
              routes: routes,
              arguments: arguments,
            );
            await tester.pumpAndSettle();
            final button = unavailable
                ? find.text('Välj skärmbild')
                : find.byKey(ValueKey(key));
            expect(button, findsOneWidget);
            await tester.ensureVisible(button);
            await tester.tap(button);
            await tester.pumpAndSettle();
            expect(routes, [Routes.photoImport]);
            expect(
              (arguments.single! as PhotoContinuesImportRouteArgs).sourceUrl,
              url,
            );
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.byType(OnboardingImportPage), findsOneWidget);
          },
        );
      }

      testWidgets('a link that could not be read offers another link and no '
          'second Tillbaka', (tester) async {
        await start(
          tester,
          'https://www.youtube.com/watch?v=abcdefghijk',
          Future.value(
            ImportManagerResult.failure(
              'unavailable',
              errorCode: ImportErrorCode.youtubeUnavailable,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tillbaka'), findsNothing);
        await tester.tap(find.text('Prova en annan länk'));
        await tester.pumpAndSettle();
        expect(find.text('Prova en annan länk'), findsNothing);
        expect(find.byType(TextField), findsOneWidget);
      });

      testWidgets('cancelling prevents a late result opening the editor', (
        tester,
      ) async {
        final routes = <String?>[];
        final reply = Completer<ImportManagerResult>();
        await start(
          tester,
          'https://example.com/kaka',
          reply.future,
          routes: routes,
        );
        final progress = tester.widget<ImportProgressWidget>(
          find.byType(ImportProgressWidget),
        );
        expect(progress.elapsed, isNotNull);
        await tester.tap(find.text('Avbryt'));
        await tester.pump();
        reply.complete(ImportManagerResult.success(RecipeFactory.build()));
        await tester.pumpAndSettle();
        expect(routes, isEmpty);
        expect(find.byType(ImportProgressWidget), findsNothing);
        expect(find.text('https://example.com/kaka'), findsOneWidget);
      });

      testWidgets('the editor opens a template and returns to onboarding', (
        tester,
      ) async {
        final args = <Object?>[];
        await start(
          tester,
          'https://example.com/kaka',
          Future.value(ImportManagerResult.success(RecipeFactory.build())),
          arguments: args,
        );
        await tester.pumpAndSettle();
        final form = args.single! as Map;
        expect(form['initialRecipe'], isNotNull);
        expect(form['isTemplate'], isTrue);
        expect(form['navigateToDetailOnSave'], isFalse);
      });

      testWidgets(
        'the imported-recipe notice is the success tint with no border and an '
        'onSuccessContainer glyph',
        (tester) async {
          when(
            () => manager.autoImport(
              any(),
              preferredStrategy: any(named: 'preferredStrategy'),
              options: any(named: 'options'),
              onProgress: any(named: 'onProgress'),
            ),
          ).thenAnswer(
            (_) async => ImportManagerResult.success(
              RecipeFactory.build(title: 'Köttbullar'),
            ),
          );
          await _pump(tester, theme);

          await tester.enterText(
            find.byType(TextField),
            'https://example.com/kottbullar',
          );
          await tester.pump();
          await tester.tap(find.byType(OutlinedButton).first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          final title = find.text('Köttbullar', skipOffstage: false);
          expect(title, findsOneWidget);
          final box = _boxAbove(tester, title);
          expect(box.color, modeColors.surfaceTintSuccess);
          expect(box.border, isNull);
          expect(
            _glyphColor(tester, ButleryIcons.circleCheck),
            modeColors.onSuccessContainer,
          );
        },
      );

      testWidgets(
        'link, photo and archive are three cards, the photo card with an ink glyph',
        (tester) async {
          await _pump(tester, theme);
          final l10n = AppLocalizations.of(
            tester.element(find.byType(OnboardingImportPage)),
          );

          expect(find.text(l10n.onboardingImportLinkCardTitle), findsOneWidget);
          expect(
            find.text(l10n.onboardingImportPhotoCardTitle),
            findsOneWidget,
          );
          expect(
            find.text(l10n.onboardingImportArchiveCardTitle),
            findsOneWidget,
          );
          final glyph = find.byIcon(ButleryIcons.camera);
          expect(glyph, findsOneWidget);
          expect(_glyphColor(tester, ButleryIcons.camera), cs.onSurface);
          expect(find.byIcon(ButleryIcons.archive), findsOneWidget);
        },
      );

      testWidgets('the photo and archive cards open their own routes', (
        tester,
      ) async {
        final routes = <String?>[];
        await _pump(tester, theme, routes: routes);
        final l10n = AppLocalizations.of(
          tester.element(find.byType(OnboardingImportPage)),
        );

        await tester.tap(find.text(l10n.onboardingImportArchiveCardTitle));
        await tester.pump();
        expect(routes, [Routes.importFromArchive]);

        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.onboardingImportPhotoCardTitle));
        await tester.pump();
        expect(routes, [Routes.importFromArchive, Routes.photoImport]);
      });

      testWidgets(
        'Importera shows only while there is a link in the field',
        (tester) async {
          await _pump(tester, theme);
          final l10n = AppLocalizations.of(
            tester.element(find.byType(OnboardingImportPage)),
          );
          final importButton = find.text(l10n.importRecipeTitle);

          expect(importButton, findsNothing);

          await tester.enterText(
            find.byType(TextField),
            'https://example.com/kottbullar',
          );
          await tester.pump();
          expect(importButton, findsOneWidget);

          await tester.enterText(find.byType(TextField), '');
          await tester.pump();
          expect(importButton, findsNothing);
        },
      );
    });
  }

  group('a link AI was not allowed to read (BUT-2609)', () {
    late AiNotRead? reason;
    late List<String?> routes;

    Future<void> import(WidgetTester tester) async {
      reason = AiNotRead.consentMissing;
      when(
        () => manager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer(
        (_) async => reason == null
            ? ImportManagerResult.success(RecipeFactory.build())
            : ImportManagerResult.assistance(
                extractedText: 'bildtexten',
              ).withAiNotRead(reason),
      );
      await _pump(tester, AppTheme.lightTheme, routes: routes = []);
      await tester.enterText(
        find.byType(TextField),
        'https://example.com/kottbullar',
      );
      await tester.pump();
      await tester.tap(find.byType(OutlinedButton).first);
      await tester.pumpAndSettle();
      expect(find.text('Vill du att AI läser texten?'), findsOneWidget);
    }

    testWidgets('a yes saves the consent, reads again and opens the recipe', (
      tester,
    ) async {
      final consent = _Consent();
      GetIt.instance.registerSingleton<ConsentService>(consent);
      await import(tester);

      reason = null;
      await tester.tap(find.text('Ja, läs texten'));
      await tester.pumpAndSettle();

      expect(consent.granted, ConsentPurpose.aiProcessing);
      expect(routes, [Routes.manualEntry]);
    });

    testWidgets('a no keeps the text available for manual selection', (
      tester,
    ) async {
      await import(tester);

      await tester.tap(find.text('Nej tack'));
      await tester.pumpAndSettle();

      expect(find.byType(AssistedImportDialog), findsOneWidget);
      expect(find.text('Import misslyckades'), findsNothing);
      expect(routes, isEmpty);
    });
  });

  group('a link the user already has a recipe for (BUT-2484)', () {
    late List<String?> routes;

    Future<void> import(WidgetTester tester) async {
      final existing = RecipeFactory.build(id: 'old', title: 'Köttbullar');
      when(
        () => recipes.findByTitle(any()),
      ).thenAnswer((_) async => [existing]);
      when(
        () => manager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          aiWhenFewIngredients: any(named: 'aiWhenFewIngredients'),
        ),
      ).thenAnswer(
        (_) async => ImportManagerResult.success(
          RecipeFactory.build(id: 'new', title: 'Köttbullar'),
        ),
      );
      await _pump(tester, AppTheme.lightTheme, routes: routes = []);
      await tester.enterText(
        find.byType(TextField),
        'https://example.com/kottbullar',
      );
      await tester.pump();
      await tester.tap(find.byType(OutlinedButton).first);
      await tester.pumpAndSettle();
      expect(find.text('Behåll befintligt'), findsOneWidget);
      expect(routes, isNot(contains(Routes.manualEntry)));
    }

    testWidgets('keeping the existing one opens nothing and stays here', (
      tester,
    ) async {
      await import(tester);
      // The wizard's page offers no write to the stored recipe.
      expect(find.text('Ersätt med nytt'), findsNothing);

      await tester.tap(find.text('Behåll befintligt'));
      await tester.pumpAndSettle();

      expect(routes, isNot(contains(Routes.manualEntry)));
      expect(routes, isNot(contains(Routes.recipeDetail)));
      expect(find.byType(OnboardingImportPage), findsOneWidget);
    });

    testWidgets('saving as new opens the editor', (tester) async {
      await import(tester);

      await tester.tap(find.text('Spara som nytt'));
      await tester.pumpAndSettle();

      expect(routes.last, Routes.manualEntry);
    });
  });

  testWidgets('a recipe link is held for after the introduction, not read '
      '(BUT-681)', (tester) async {
    DeepLinkHandler().reset();
    addTearDown(DeepLinkHandler().reset);
    final routes = <String?>[];
    await _pump(tester, AppTheme.lightTheme, routes: routes);

    await tester.enterText(
      find.byType(TextField),
      'https://butlery.se/r/$linkedRecipeCode',
    );
    await tester.pump();
    await tester.tap(find.byType(OutlinedButton).first);
    await tester.pumpAndSettle();

    expect(
      find.text('Receptet öppnas när introduktionen är klar.'),
      findsOneWidget,
    );
    expect(routes, isEmpty);
    expect(DeepLinkHandler().debugInfo['has_pending_link'], isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    verifyZeroInteractions(manager);
  });

  testWidgets('a link saved for later is said so and leaves the field', (
    tester,
  ) async {
    final connectivity = _OfflineConnectivity();
    GetIt.instance.registerSingleton<ConnectivityMonitoringService>(
      connectivity,
    );
    final before = AutoSaveManager.defaultOwnerIdProvider;
    AutoSaveManager.defaultOwnerIdProvider = () => 'me';
    addTearDown(() => AutoSaveManager.defaultOwnerIdProvider = before);
    await _pump(tester, AppTheme.lightTheme);

    await tester.enterText(
      find.byType(TextField),
      'https://example.com/kottbullar',
    );
    await tester.pump();
    await tester.tap(find.byType(OutlinedButton).first);
    await tester.pumpAndSettle();

    expect(find.text('Inget nät. Länken är sparad.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });
}
