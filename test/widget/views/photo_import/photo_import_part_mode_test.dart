/// The photo screen opened for one missing part of a dish: it is titled with
/// the part, offers no heirloom or draft, hands the recipe or "write it in"
/// back to the form, and never opens a new import.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:image_picker/image_picker.dart' show ImageSource;

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/utils/os_permission_helper.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_ai_offer_mixin.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_draft.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/views/photo_import_view.dart';
import 'package:butlery/widgets/import/batch_import_preview.dart';
import 'package:butlery/widgets/import/photo_part_handback.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../test_support/base_unit_test.dart';

// Answers only what the view reads; anything else reaches noSuchMethod and
// fails the test loudly.
class _PartFakeViewModel extends ChangeNotifier
    implements PhotoImportViewModel {
  _PartFakeViewModel({
    this.recipes = const [],
    this.imageStaged = false,
    this.notice,
  });

  final List<Recipe> recipes;
  final bool imageStaged;
  final PhotoPermissionNotice? notice;
  int noticeCleared = 0;
  int cameraPicks = 0;
  int draftSwitchedOff = 0;

  @override
  Future<void> pickImageFromCamera() async => cameraPicks++;

  @override
  void disableDraftPersistence() => draftSwitchedOff++;

  @override
  int get droppedRecipeCount => 0;

  @override
  bool get canAskAiToRead => false;

  @override
  Future<void> askAiToRead() async {}

  @override
  PhotoPermissionResolver? permissionResolver;

  @override
  String get ocrText => 'Vaniljkräm\n2 äggulor';

  @override
  double? get confidence => 0.9;

  @override
  List<Recipe> get parsedRecipes => recipes;

  @override
  bool get hasMultipleRecipes => recipes.length > 1;

  @override
  bool get hasOcrResult => recipes.isNotEmpty;

  @override
  bool get hasImage => imageStaged;

  @override
  Uint8List? get imageBytes => base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  @override
  List<Uint8List> get pageImages => [imageBytes!];

  @override
  bool get hasMultiplePages => false;

  @override
  bool get canAddPage => false;

  @override
  bool get hasHeirloomContent => false;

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
  bool get isHeirloom => false;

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
  int get pageCount => imageStaged ? 1 : 0;

  @override
  double? get qualityScore => null;

  @override
  PhotoPermissionNotice? get permissionNotice => notice;

  @override
  void clearPermissionNotice() => noticeCleared++;

  @override
  Future<PhotoImportDraft?> loadPersistedDraft() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Recipe _recipe(String title) => Recipe(
  core: RecipeCore(
    id: 'r_$title',
    title: title,
    description: '',
    ingredients: const ['4 äggulor'],
    instructions: const ['Vispa.'],
    mealType: 'Dessert',
  ),
  type: RecipeType.personal,
);

const _args = PhotoPartRouteArgs(name: 'Vaniljkräm', dish: 'Prinsesstårta');

void main() {
  late AppLocalizations sv;
  PhotoPartOutcome? outcome;
  var answered = false;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
    sv = await AppLocalizations.delegate.load(const Locale('sv'));
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();
    outcome = null;
    answered = false;
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    production.ServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<_PartFakeViewModel> openFromForm(
    WidgetTester tester,
    _PartFakeViewModel vm, {
    double textScale = 1,
  }) async {
    TestServiceLocator.registerMock<PhotoImportViewModel>(vm);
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                outcome = await PhotoPartHandback.open(context, _args);
                answered = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
        onGenerateRoute: (settings) {
          expect(settings.name, Routes.photoImport);
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (_) =>
                PhotoImportView(part: settings.arguments as PhotoPartRouteArgs),
          );
        },
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return vm;
  }

  testWidgets('is titled with the part, starts the camera, saves no draft and '
      'shows neither the heirloom hint nor the usual button', (tester) async {
    final vm = await openFromForm(tester, _PartFakeViewModel());

    expect(find.text('Vaniljkräm'), findsOneWidget);
    expect(find.text(sv.importFromPhoto), findsNothing);
    expect(
      find.text(sv.missingPartPhotoExplain('Vaniljkräm', 'Prinsesstårta')),
      findsOneWidget,
    );
    expect(find.text(sv.importPhotoHeirloomHint), findsNothing);
    expect(vm.cameraPicks, 1);
    expect(vm.draftSwitchedOff, 1);
  });

  testWidgets('a read recipe is put into the dish and handed back', (
    tester,
  ) async {
    final recipe = _recipe('Vaniljkräm');
    await openFromForm(tester, _PartFakeViewModel(recipes: [recipe]));

    expect(find.text(sv.importProceedToEdit), findsNothing);
    final putIn = find.text(sv.missingPartPhotoPutIn('Prinsesstårta'));
    await tester.ensureVisible(putIn);
    await tester.tap(putIn);
    await tester.pumpAndSettle();

    expect(answered, isTrue);
    expect((outcome! as PhotoPartRead).recipe, same(recipe));
  });

  testWidgets('"continue without reading" hands back write-it-in and opens no '
      'new import', (tester) async {
    await openFromForm(tester, _PartFakeViewModel(imageStaged: true));

    final write = find.text(sv.importContinueWithoutOcr);
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();

    expect(outcome, isA<PhotoPartWriteIn>());
  });

  testWidgets('going back gives no answer, so the part stays missing', (
    tester,
  ) async {
    await openFromForm(tester, _PartFakeViewModel());

    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.pop();
    await tester.pumpAndSettle();

    expect(answered, isTrue);
    expect(outcome, isNull);
  });

  testWidgets('holds at text scale 2.0', (tester) async {
    await openFromForm(
      tester,
      _PartFakeViewModel(recipes: [_recipe('Vaniljkräm')]),
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
    expect(
      find.text(sv.missingPartPhotoPutIn('Prinsesstårta')),
      findsOneWidget,
    );
  });

  testWidgets('"write it yourself" on a permission notice hands back '
      'write-it-in instead of opening manual entry', (tester) async {
    final vm = await openFromForm(
      tester,
      _PartFakeViewModel(
        notice: const PhotoPermissionNotice(
          source: ImageSource.gallery,
          outcome: OsPermissionOutcome.denied,
        ),
      ),
    );

    final write = find.byKey(const ValueKey('permission-fallback-write'));
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();

    expect(vm.noticeCleared, 1);
    expect(outcome, isA<PhotoPartWriteIn>());
  });

  testWidgets('two recipes on the page go through the hand-back, not the '
      'batch picker', (tester) async {
    final cream = _recipe('Vaniljkräm');
    await openFromForm(
      tester,
      _PartFakeViewModel(recipes: [_recipe('Kladdkaka'), cream]),
    );

    final many = find.text(sv.importMultipleRecipesFound(2));
    await tester.ensureVisible(many);
    await tester.tap(many);
    await tester.pumpAndSettle();

    expect(find.byType(BatchImportPreview), findsNothing);
    expect((outcome! as PhotoPartRead).recipe, same(cream));
  });

  testWidgets('two recipes none named like the part ask which one, still '
      'without the batch picker', (tester) async {
    await openFromForm(
      tester,
      _PartFakeViewModel(recipes: [_recipe('Kladdkaka'), _recipe('Våfflor')]),
    );

    final many = find.text(sv.importMultipleRecipesFound(2));
    await tester.ensureVisible(many);
    await tester.tap(many);
    await tester.pumpAndSettle();

    expect(find.byType(BatchImportPreview), findsNothing);
    expect(find.text(sv.missingPartPhotoWhich('Vaniljkräm')), findsOneWidget);
  });

  // BUT-2484 del 4: the same screen reading one gap of an import under review.
  group('a gap photo', () {
    PhotoGapOutcome? read;
    setUp(() => read = null);

    Future<void> openForGap(WidgetTester tester, _PartFakeViewModel vm) async {
      TestServiceLocator.registerMock<PhotoImportViewModel>(vm);
      tester.view.physicalSize = const Size(900, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('sv'),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                read = await PhotoPartHandback.openForGap(
                  context,
                  ImportGap.steps,
                );
                answered = true;
              },
              child: const Text('open'),
            ),
          ),
          onGenerateRoute: (settings) => MaterialPageRoute<Object?>(
            settings: settings,
            builder: (_) => PhotoImportView(
              gap: (settings.arguments as PhotoGapRouteArgs).gap,
              continuesImport: true,
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('is titled with the gap, starts the camera, saves no draft and '
        'hands the reading back', (tester) async {
      final recipe = _recipe('Laxpudding');
      final vm = _PartFakeViewModel(recipes: [recipe]);
      await openForGap(tester, vm);

      expect(find.text(sv.a11yImportGapPhoto('stegen')), findsOneWidget);
      expect(find.text(sv.importGapPhotoExplain('stegen')), findsOneWidget);
      expect(find.text(sv.importPhotoHeirloomHint), findsNothing);
      expect(vm.cameraPicks, 1);
      expect(vm.draftSwitchedOff, 1);

      await tap(tester, find.text(sv.importGapPhotoUse));

      expect((read! as PhotoGapRead).recipe, same(recipe));
      expect((read! as PhotoGapRead).text, vm.ocrText);
      expect(find.byType(PhotoImportView), findsNothing);
    });

    testWidgets('going back gives no answer', (tester) async {
      await openForGap(tester, _PartFakeViewModel());

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      expect(answered, isTrue);
      expect(read, isNull);
    });

    testWidgets('"continue without reading" hands back write-it-in', (
      tester,
    ) async {
      await openForGap(tester, _PartFakeViewModel(imageStaged: true));

      await tap(tester, find.text(sv.importContinueWithoutOcr));

      expect(read, isA<PhotoGapWriteIn>());
    });

    testWidgets('two recipes ask which one; cancelling stays on the photo and '
        'choosing hands that one back', (tester) async {
      final second = _recipe('Våfflor');
      await openForGap(
        tester,
        _PartFakeViewModel(recipes: [_recipe('Kladdkaka'), second]),
      );
      expect(find.text(sv.importMultipleRecipesFound(2)), findsNothing);

      await tap(tester, find.text(sv.importGapPhotoUse));
      expect(find.text(sv.importGapPhotoWhich('stegen')), findsOneWidget);
      await tap(
        tester,
        find.byKey(const ValueKey('photo_part_choice_cancel')),
      );
      expect(answered, isFalse);
      expect(find.byType(PhotoImportView), findsOneWidget);

      await tap(tester, find.text(sv.importGapPhotoUse));
      await tap(tester, find.byKey(const ValueKey('photo_part_choice_1')));
      expect((read! as PhotoGapRead).recipe, same(second));
    });
  });
}
