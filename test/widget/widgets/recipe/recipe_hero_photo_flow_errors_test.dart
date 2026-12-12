/// The failure and offline paths of the recipe photo camera: a refused cover
/// write, and a cook snap that fails, throws or is queued. Setup copied from
/// `recipe_hero_photo_flow_test.dart`.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/recipe/recipe_hero_photo_flow.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/service_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockCookSnapService extends Mock implements CookSnapService {}

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockStorageService storage;
  late MockImagePickerService picker;
  late _MockCookSnapService cookSnaps;
  late File picked;

  const oldUrls = [
    'https://example.com/old-1.jpg',
    'https://example.com/old-2.jpg',
  ];
  const newUrl = 'https://example.com/new.jpg';

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(ImageSource.gallery);
    registerFallbackValue(CookSnapVisibility.sameAsRecipe);
    registerFallbackValue(File('fallback'));
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    picked = File('/tmp/picked-hero.jpg');

    recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(isInitialized: true);
    when(
      () => recipeService.updateRecipeContentOutcome(
        recipeId: any(named: 'recipeId'),
        imageUrls: any(named: 'imageUrls'),
      ),
    ).thenAnswer((_) async => RecipeUpdateOutcome.saved);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    storage = MockStorageService();
    when(
      () => storage.uploadRecipeImage(any(), any()),
    ).thenAnswer((_) async => const ImageUploadResult(imageUrl: newUrl));
    when(() => storage.deleteRecipeImage(any())).thenAnswer((_) async {});
    TestServiceLocator.registerMock<StorageService>(storage);

    picker = MockImagePickerService();
    when(() => picker.pickImage(any())).thenAnswer((_) async => picked);
    TestServiceLocator.registerMock<ImagePickerService>(picker);

    cookSnaps = _MockCookSnapService();
    when(
      () => cookSnaps.addCookSnap(
        recipeId: any(named: 'recipeId'),
        recipeAuthorId: any(named: 'recipeAuthorId'),
        recipeName: any(named: 'recipeName'),
        source: any(named: 'source'),
        pickedFile: any(named: 'pickedFile'),
        visibility: any(named: 'visibility'),
      ),
    ).thenAnswer((_) async => null);
    TestServiceLocator.registerMock<CookSnapService>(cookSnaps);
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  Future<AppLocalizations> pumpFlow(
    WidgetTester tester, {
    bool isPublic = false,
  }) async {
    final vm = MockRecipeDetailViewModel()
      ..setRecipeDetailState(
        recipe: RecipeFactory.build(
          id: 'recipe-hero-1',
          title: 'Pannkakor',
          imageUrls: oldUrls,
          isPublic: isPublic,
        ),
      );
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<RecipeDetailViewModel>.value(
          value: vm,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => RecipeHeroPhotoFlow.run(context),
              child: const Text('camera'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('camera'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.text('camera')));
  }

  Future<void> chooseGallery(WidgetTester tester, AppLocalizations l10n) async {
    await tester.tap(find.text(l10n.commonSelectFromGallery));
    await tester.pumpAndSettle();
  }

  Future<List<String>> verifyCoverWrittenOnce() async {
    final captured = verify(
      () => recipeService.updateRecipeContentOutcome(
        recipeId: 'recipe-hero-1',
        imageUrls: captureAny(named: 'imageUrls'),
      ),
    ).captured;
    expect(captured, hasLength(1));
    return (captured.single as List).cast<String>();
  }

  void verifyNoSnap() => verifyNever(
    () => cookSnaps.addCookSnap(
      recipeId: any(named: 'recipeId'),
      recipeAuthorId: any(named: 'recipeAuthorId'),
      recipeName: any(named: 'recipeName'),
      source: any(named: 'source'),
      pickedFile: any(named: 'pickedFile'),
      visibility: any(named: 'visibility'),
    ),
  );

  void stubSnap(Future<CookSnapAddResult?> Function() answer) => when(
    () => cookSnaps.addCookSnap(
      recipeId: any(named: 'recipeId'),
      recipeAuthorId: any(named: 'recipeAuthorId'),
      recipeName: any(named: 'recipeName'),
      source: any(named: 'source'),
      pickedFile: any(named: 'pickedFile'),
      visibility: any(named: 'visibility'),
    ),
  ).thenAnswer((_) => answer());

  Future<void> answerYes(WidgetTester tester, AppLocalizations l10n) async {
    await chooseGallery(tester, l10n);
    await tester.tap(find.text(l10n.recipePhotoAlsoSnapYes));
    await tester.pumpAndSettle();
  }

  testWidgets('a refused recipe update says the photo failed and never offers '
      'a cook snap', (tester) async {
    when(
      () => recipeService.updateRecipeContentOutcome(
        recipeId: any(named: 'recipeId'),
        imageUrls: any(named: 'imageUrls'),
      ),
    ).thenAnswer((_) async => RecipeUpdateOutcome.mayHaveWritten);
    final l10n = await pumpFlow(tester);
    await chooseGallery(tester, l10n);

    expect(find.text(l10n.recipeHeroPhotoFailed), findsOneWidget);
    expect(find.text(l10n.recipePhotoAlsoSnapTitle), findsNothing);
    await verifyCoverWrittenOnce();
    verifyNoSnap();
    verifyNever(() => storage.deleteRecipeImage(any()));
  });

  testWidgets('a refusal before any write removes the unused upload', (
    tester,
  ) async {
    when(
      () => recipeService.updateRecipeContentOutcome(
        recipeId: any(named: 'recipeId'),
        imageUrls: any(named: 'imageUrls'),
      ),
    ).thenAnswer((_) async => RecipeUpdateOutcome.refusedBeforeWrite);
    final l10n = await pumpFlow(tester);
    await chooseGallery(tester, l10n);

    expect(find.text(l10n.recipeHeroPhotoFailed), findsOneWidget);
    verify(() => storage.deleteRecipeImage(newUrl)).called(1);
    verifyNoSnap();
  });

  testWidgets('a cook snap that comes back empty says the upload failed', (
    tester,
  ) async {
    final l10n = await pumpFlow(tester);
    await answerYes(tester, l10n);

    expect(find.text(l10n.cookSnapErrorUpload), findsOneWidget);
    expect(find.text(l10n.cookSnapQueuedOffline), findsNothing);
  });

  testWidgets('a cook snap that throws says the upload failed', (tester) async {
    stubSnap(() async => throw Exception('boom'));
    final l10n = await pumpFlow(tester);
    await answerYes(tester, l10n);

    expect(find.text(l10n.cookSnapErrorUpload), findsOneWidget);
  });

  testWidgets('a cook snap queued offline says it will be sent later, not '
      'that it failed', (tester) async {
    stubSnap(() async => const CookSnapAddResult.queued());
    final l10n = await pumpFlow(tester);
    await answerYes(tester, l10n);

    expect(find.text(l10n.cookSnapQueuedOffline), findsOneWidget);
    expect(find.text(l10n.cookSnapErrorUpload), findsNothing);
  });

  testWidgets('on a public recipe the visibility the user picks is the one '
      'the cook snap is added with', (tester) async {
    final l10n = await pumpFlow(tester, isPublic: true);
    await answerYes(tester, l10n);

    await tester.tap(
      find.byKey(const ValueKey('cook-snap-visibility-only-me')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.cookSnapVisibilityConfirm));
    await tester.pumpAndSettle();

    final captured = verify(
      () => cookSnaps.addCookSnap(
        recipeId: any(named: 'recipeId'),
        recipeAuthorId: any(named: 'recipeAuthorId'),
        recipeName: any(named: 'recipeName'),
        source: any(named: 'source'),
        pickedFile: any(named: 'pickedFile'),
        visibility: captureAny(named: 'visibility'),
      ),
    ).captured;
    expect(captured, [CookSnapVisibility.onlyMe]);
  });
}
