/// BUT-2455: "Fortsätt" on the photo import hands the recipe the reading
/// already produced to the recipe form. Parsing the OCR text a second time
/// lost the line joining and counted the import twice.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';
import 'package:butlery/models/recipe/heirloom_draft.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_draft.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_ai_offer_mixin.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:butlery/views/photo_import_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockTextImportViewModel extends Mock implements TextImportViewModel {}

class _MockUserService extends Mock implements UserService {}

class _MockHeirloomBridge extends Mock implements HeirloomBridge {}

// Answers only what the view reads once a reading has finished; anything else
// reaches noSuchMethod and fails the test loudly.
class _ReadFakeViewModel extends ChangeNotifier
    implements PhotoImportViewModel {
  @override
  int get droppedRecipeCount => 0;

  @override
  bool get canAskAiToRead => false;

  @override
  Future<void> askAiToRead() async {}

  _ReadFakeViewModel(
    this.recipes, {
    this.relatedRecipeNames = const [],
    this.heirloom = false,
    this.scanStored = true,
  });

  final bool heirloom;

  /// False makes the upload of the scan fail.
  final bool scanStored;

  @override
  Future<Recipe?> withHeirloomScan(Recipe recipe) async =>
      scanStored ? recipe.copyWith(description: 'med skannen') : null;

  @override
  Uint8List? get imageBytes => heirloom ? Uint8List.fromList(_png) : null;

  @override
  String get heirloomWriterName => 'Farmor';

  @override
  int? get heirloomYear => null;

  @override
  String get heirloomNote => '';

  @override
  List<Uint8List> get pageImages => const [];

  @override
  bool get hasMultiplePages => false;

  @override
  bool get canAddPage => false;

  @override
  bool get isOfflineQueued => false;

  @override
  bool get hasHeirloomContent => false;

  int galleryOpened = 0;
  int photosCleared = 0;

  @override
  void clearPhoto() => photosCleared++;

  @override
  Future<void> pickImageFromGallery() async => galleryOpened++;

  @override
  Future<void> loadImagesFromPaths(List<String> paths) async {}

  @override
  String? consumeInfoMessage() => null;

  final List<Recipe> recipes;

  @override
  final List<String> relatedRecipeNames;

  @override
  PhotoPermissionResolver? permissionResolver;

  @override
  String get ocrText => '1. Blanda allt.\nGrädda i ugnen.';

  @override
  double? get confidence => 0.9;

  @override
  List<Recipe> get parsedRecipes => recipes;

  @override
  bool get hasMultipleRecipes => recipes.length > 1;

  @override
  bool get hasOcrResult => true;

  @override
  bool get hasImage => heirloom;

  @override
  PhotoAiOfferReason? get aiOffer => null;

  @override
  bool get aiConsentAlreadyGiven => false;

  @override
  bool get hasError => false;

  @override
  String? get error => null;

  @override
  bool get isProcessing => false;

  @override
  bool get isHeirloom => heirloom;

  @override
  bool get isHandwritten => false;

  @override
  bool get canToggleHandwritten => true;

  @override
  bool get canRetryOcr => false;

  @override
  bool get canReadPages => false;

  @override
  int get unreadPageCount => 0;

  @override
  int get pageCount => 0;

  @override
  double? get qualityScore => null;

  @override
  PhotoPermissionNotice? get permissionNotice => null;

  @override
  Future<PhotoImportDraft?> loadPersistedDraft() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// A 1x1 transparent PNG.
const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

Recipe _recipe(String id) => Recipe(
  core: RecipeCore(
    id: id,
    title: 'Kycklinggryta',
    description: '',
    ingredients: const ['2 dl grädde'],
    instructions: const ['Blanda allt.', 'Grädda i ugnen.'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

void main() {
  late _MockTextImportViewModel textVm;
  late _MockHeirloomBridge bridge;
  late List<RouteSettings> pushed;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerFallbackValue(HeirloomDraft(imageBytes: Uint8List(0)));
    registerFallbackValue(_recipe('fallback'));
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();

    textVm = _MockTextImportViewModel();
    when(() => textVm.parseText()).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<TextImportViewModel>(textVm);

    final userService = _MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    TestServiceLocator.registerMock<UserService>(userService);

    bridge = _MockHeirloomBridge();
    TestServiceLocator.registerMock<HeirloomBridge>(bridge);
    pushed = [];
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    production.ServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<_ReadFakeViewModel> pressProceed(
    WidgetTester tester,
    List<Recipe> recipes, {
    List<String> relatedNames = const [],
    PhotoImportView view = const PhotoImportView(),
    bool heirloom = false,
    bool scanStored = true,
  }) async {
    final viewModel = _ReadFakeViewModel(
      recipes,
      relatedRecipeNames: relatedNames,
      heirloom: heirloom,
      scanStored: scanStored,
    );
    TestServiceLocator.registerMock<PhotoImportViewModel>(viewModel);
    tester.view.physicalSize = const Size(900, 4000);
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
        home: view,
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('next')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    final sv = await AppLocalizations.delegate.load(const Locale('sv'));
    final button = find.text(sv.importProceedToEdit);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    return viewModel;
  }

  testWidgets('one parsed recipe opens the form with exactly that recipe', (
    tester,
  ) async {
    final recipe = _recipe('r1');
    await pressProceed(tester, [recipe]);

    expect(pushed, hasLength(1));
    expect(pushed.single.name, Routes.manualEntry);
    final args = pushed.single.arguments! as Map<String, Object?>;
    expect(args['initialRecipe'], same(recipe));
    expect(args['isTemplate'], isTrue);
    expect(args[ManualEntryRoute.relatedRecipeNamesKey], isEmpty);
    verify(() => bridge.bindToAll(['r1'])).called(1);
    verifyNever(() => textVm.parseText());
    // Pushed, not replaced: back from the form returns to the reading.
    expect(
      find.byType(PhotoImportView, skipOffstage: false),
      findsOneWidget,
    );
  });

  for (final (how, result, cleared) in [
    ('throwing the import away', RecipeFormExit.discarded, 1),
    ('saving the recipe', _recipe('saved'), 1),
    ('going back', null, 0),
  ]) {
    testWidgets('$how clears the photo $cleared times', (tester) async {
      final viewModel = await pressProceed(tester, [_recipe('r1')]);
      expect(viewModel.photosCleared, 0);

      Navigator.of(tester.element(find.text('next'))).pop<Object?>(result);
      await tester.pumpAndSettle();

      expect(viewModel.photosCleared, cleared);
    });
  }

  testWidgets('the names the reading found go to the form with the recipe', (
    tester,
  ) async {
    await pressProceed(tester, [_recipe('r1')], relatedNames: ['Pressgurka']);

    final args = pushed.single.arguments! as Map<String, Object?>;
    expect(args[ManualEntryRoute.relatedRecipeNamesKey], ['Pressgurka']);
  });

  testWidgets('no parsed recipe falls back to the text screen with the text', (
    tester,
  ) async {
    await pressProceed(tester, const []);

    expect(pushed, hasLength(1));
    expect(pushed.single.name, Routes.smartImport);
    final args = pushed.single.arguments! as SmartImportRouteArgs;
    expect(args.text, '1. Blanda allt.\nGrädda i ugnen.');
    // The box carries on the photo's import and reads the text as the photo's.
    expect(args.continuesImport, isTrue);
    verifyNever(() => bridge.bindToAll(any()));
    verifyNever(() => textVm.parseText());
  });

  group('a recipe the user already has', () {
    late MockUnifiedRecipeService service;

    setUp(() {
      service =
          TestServiceLocator.get<UnifiedRecipeService>()
              as MockUnifiedRecipeService;
      when(() => service.updateRecipe(any())).thenAnswer((_) async => true);
      when(() => service.deleteSourceText(any())).thenAnswer((_) async => true);
      when(
        () => service.findByTitle('Kycklinggryta'),
      ).thenAnswer((_) async => [_recipe('stored')]);
    });

    testWidgets('asks first, and a dismissed question opens nothing and '
        'keeps no heirloom scan', (tester) async {
      final sv = await AppLocalizations.delegate.load(const Locale('sv'));
      await pressProceed(tester, [_recipe('r1')], heirloom: true);

      expect(find.text(sv.duplicateMergeSaveAsNew), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.text(sv.duplicateMergeSaveAsNew), findsNothing);
      expect(pushed, isEmpty);
      verifyNever(() => bridge.setDraft(any()));
      verifyNever(() => bridge.bindToAll(any()));
    });

    testWidgets('replaced gets the scan on the stored recipe', (tester) async {
      final sv = await AppLocalizations.delegate.load(const Locale('sv'));
      final viewModel = await pressProceed(tester, [
        _recipe('r1'),
      ], heirloom: true);

      await tester.tap(find.text(sv.duplicateMergeReplaceWithNew));
      await tester.pumpAndSettle();

      final written =
          verify(() => service.updateRecipe(captureAny())).captured.single
              as Recipe;
      expect(written.id, 'stored');
      expect(written.description, 'med skannen');
      expect(pushed.single.name, Routes.recipeDetail);
      expect(viewModel.photosCleared, 1);
    });

    testWidgets('is not written when the scan cannot be stored', (
      tester,
    ) async {
      final sv = await AppLocalizations.delegate.load(const Locale('sv'));
      final viewModel = await pressProceed(
        tester,
        [_recipe('r1')],
        heirloom: true,
        scanStored: false,
      );

      await tester.tap(find.text(sv.duplicateMergeReplaceWithNew));
      await tester.pumpAndSettle();

      verifyNever(() => service.updateRecipe(any()));
      expect(find.textContaining(sv.recipeSaveFailed), findsOneWidget);
      expect(pushed, isEmpty);
      expect(viewModel.photosCleared, 0);
    });

    testWidgets('keeps the photo until the stored recipe is written', (
      tester,
    ) async {
      final sv = await AppLocalizations.delegate.load(const Locale('sv'));
      when(() => service.updateRecipe(any())).thenAnswer((_) async => false);
      final viewModel = await pressProceed(tester, [_recipe('r1')]);

      await tester.tap(find.text(sv.duplicateMergeBestFields));
      await tester.pumpAndSettle();
      expect(viewModel.photosCleared, 0);

      when(() => service.updateRecipe(any())).thenAnswer((_) async => true);
      await tester.tap(find.text(sv.commonRetry));
      await tester.pumpAndSettle();
      expect(viewModel.photosCleared, 1);
    });

    testWidgets('saved as new opens the form with the scan bound to it', (
      tester,
    ) async {
      final sv = await AppLocalizations.delegate.load(const Locale('sv'));
      await pressProceed(tester, [_recipe('r1')], heirloom: true);

      await tester.tap(find.text(sv.duplicateMergeSaveAsNew));
      await tester.pumpAndSettle();

      expect(pushed.single.name, Routes.manualEntry);
      verifyInOrder([
        () => bridge.setDraft(any()),
        () => bridge.bindToAll(['r1']),
      ]);
    });
  });

  group('a screenshot of a video', () {
    const video = 'https://youtu.be/dQw4w9WgXcQ';
    const ofVideo = PhotoImportView(continuesImport: true, sourceUrl: video);

    testWidgets('opens the gallery at once and gives the recipe the video as '
        'its source', (tester) async {
      final viewModel = await pressProceed(
        tester,
        [_recipe('r1')],
        view: ofVideo,
      );

      expect(viewModel.galleryOpened, 1);
      final args = pushed.single.arguments! as Map<String, Object?>;
      expect((args['initialRecipe']! as Recipe).sourceUrl, video);
    });

    testWidgets(
      'that gave only text takes the video along to the text screen',
      (tester) async {
        await pressProceed(tester, const [], view: ofVideo);

        expect(pushed.single.name, Routes.smartImport);
        final screen = SmartImportView.fromRouteArguments(
          pushed.single.arguments,
        );
        expect(screen.sourceUrl, video);
      },
    );

    testWidgets('shared into the app while the video is waiting for it gets '
        'the video too', (tester) async {
      AwaitedScreenshot.expect(video);
      addTearDown(() => AwaitedScreenshot.end(video));

      await pressProceed(
        tester,
        [_recipe('r1')],
        view: const PhotoImportView(initialImagePaths: ['/tmp/a.jpg']),
      );

      final args = pushed.single.arguments! as Map<String, Object?>;
      expect((args['initialRecipe']! as Recipe).sourceUrl, video);
    });

    testWidgets('and a picture shared after it does not', (tester) async {
      AwaitedScreenshot.expect(video);
      addTearDown(() => AwaitedScreenshot.end(video));
      const shared = PhotoImportView(initialImagePaths: ['/tmp/a.jpg']);

      await pressProceed(tester, [_recipe('r1')], view: shared);
      await tester.pumpWidget(const SizedBox());
      pushed.clear();
      await pressProceed(tester, [_recipe('r2')], view: shared);

      final args = pushed.single.arguments! as Map<String, Object?>;
      expect((args['initialRecipe']! as Recipe).sourceUrl, isNull);
    });

    testWidgets('no video, no source and no gallery opened by itself', (
      tester,
    ) async {
      final viewModel = await pressProceed(tester, [_recipe('r1')]);

      expect(viewModel.galleryOpened, 0);
      final args = pushed.single.arguments! as Map<String, Object?>;
      expect((args['initialRecipe']! as Recipe).sourceUrl, isNull);
    });
  });
}
