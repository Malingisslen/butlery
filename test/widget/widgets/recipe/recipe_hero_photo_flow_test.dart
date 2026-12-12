/// The camera on the recipe photo: pick, make it the cover, then optionally
/// also a cook snap. Services sit behind the production ServiceLocator, the
/// view model behind Provider, exactly as the recipe page wires them.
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

  Future<AppLocalizations> pumpFlow(WidgetTester tester) async {
    final vm = MockRecipeDetailViewModel()
      ..setRecipeDetailState(
        recipe: RecipeFactory.build(
          id: 'recipe-hero-1',
          title: 'Pannkakor',
          imageUrls: oldUrls,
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

  testWidgets('"Nej" makes the photo the first cover and keeps the old ones, '
      'adding no cook snap', (tester) async {
    final l10n = await pumpFlow(tester);
    await chooseGallery(tester, l10n);

    expect(find.text(l10n.recipePhotoAlsoSnapTitle), findsOneWidget);
    await tester.tap(find.text(l10n.recipePhotoAlsoSnapNo));
    await tester.pumpAndSettle();

    expect(await verifyCoverWrittenOnce(), [newUrl, ...oldUrls]);
    verifyNoSnap();
  });

  testWidgets('"Ja" adds the same picked file as a cook snap on this recipe', (
    tester,
  ) async {
    final l10n = await pumpFlow(tester);
    await chooseGallery(tester, l10n);

    await tester.tap(find.text(l10n.recipePhotoAlsoSnapYes));
    await tester.pumpAndSettle();

    expect(await verifyCoverWrittenOnce(), [newUrl, ...oldUrls]);
    final captured = verify(
      () => cookSnaps.addCookSnap(
        recipeId: captureAny(named: 'recipeId'),
        recipeAuthorId: any(named: 'recipeAuthorId'),
        recipeName: captureAny(named: 'recipeName'),
        source: any(named: 'source'),
        pickedFile: captureAny(named: 'pickedFile'),
        visibility: any(named: 'visibility'),
      ),
    ).captured;
    expect(captured[0], 'recipe-hero-1');
    expect(captured[1], 'Pannkakor');
    expect(identical(captured[2], picked), isTrue);
  });

  testWidgets('a failed upload says so and neither asks about a snap nor '
      'changes the recipe', (tester) async {
    when(
      () => storage.uploadRecipeImage(any(), any()),
    ).thenAnswer((_) async => null);
    final l10n = await pumpFlow(tester);
    await chooseGallery(tester, l10n);

    expect(find.text(l10n.recipeHeroPhotoFailed), findsOneWidget);
    expect(find.text(l10n.recipePhotoAlsoSnapTitle), findsNothing);
    verifyNever(
      () => recipeService.updateRecipeContentOutcome(
        recipeId: any(named: 'recipeId'),
        imageUrls: any(named: 'imageUrls'),
      ),
    );
    verifyNoSnap();
  });

  testWidgets('dismissing the source sheet picks, uploads and writes nothing', (
    tester,
  ) async {
    final l10n = await pumpFlow(tester);
    expect(find.text(l10n.commonSelectFromGallery), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.text(l10n.commonSelectFromGallery), findsNothing);
    verifyNever(() => picker.pickImage(any()));
    verifyNever(() => storage.uploadRecipeImage(any(), any()));
    verifyNever(
      () => recipeService.updateRecipeContentOutcome(
        recipeId: any(named: 'recipeId'),
        imageUrls: any(named: 'imageUrls'),
      ),
    );
    verifyNoSnap();
  });
}
