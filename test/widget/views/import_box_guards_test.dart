/// Recipe text in the import box: the "does not look like a recipe" confirm
/// only lets the import through on the primary choice, the field stops at
/// 10000 characters, a link goes to the link import, and the duplicate and AI
/// questions come before anything is opened.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/heirloom_draft.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';
import 'package:butlery/services/import/heirloom_uploader.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/smart_import_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';
import 'import_box_support.dart';

class _MockHeirloomUploader extends Mock implements HeirloomUploader {}

const _kTextKey = 'text_import_draft_v1';
const _notARecipe = 'hej';
const _recipeText = 'Pannkakor\n3 dl mjöl\n6 dl mjölk\nVispa och stek.';

void main() {
  late MockTextImportViewModel mockVm;
  late MockBoxImportManager importManager;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    importManager = await setUpImportBox();
    mockVm = textImportMock(inputText: _notARecipe);
    TestServiceLocator.registerMock<TextImportViewModel>(mockVm);
  });

  tearDown(tearDownImportBox);

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<AppLocalizations> importText(
    WidgetTester tester,
    String text, {
    List<RouteSettings>? pushed,
  }) async {
    await pumpImportBox(
      tester,
      SmartImportView(initialText: text),
      pushed: pushed,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(SmartImportView)),
    );
    await tester.tap(find.byKey(importButton));
    await tester.pumpAndSettle();
    return l10n;
  }

  group('a pasted recipe the user already has', () {
    late List<RouteSettings> pushed;
    late Recipe parsed;

    setUp(() {
      pushed = [];
      parsed = RecipeFactory.build(title: 'Pannkakor');
      when(() => mockVm.inputText).thenReturn(_recipeText);
      when(() => mockVm.parseText()).thenAnswer((_) async => true);
      when(() => mockVm.parsedRecipe).thenReturn(parsed);
    });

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
      final l10n = await importText(tester, _recipeText, pushed: pushed);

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
      final l10n = await importText(tester, _recipeText, pushed: pushed);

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
      final l10n = await importText(tester, _recipeText, pushed: pushed);

      expect(find.text(l10n.duplicateMergeSaveAsNew), findsNothing);
      expect(pushed.single.name, Routes.manualEntry);
    });
  });

  group('Non-recipe confirm', () {
    late AppLocalizations l10n;

    Future<void> openConfirm(WidgetTester tester) async {
      l10n = await importText(tester, _notARecipe);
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

  testWidgets('the field stops at 10000 characters', (tester) async {
    await pumpImportBox(tester, const SmartImportView());

    await tester.enterText(find.byType(TextField), 'a' * 10050);
    await tester.pumpAndSettle();

    expect(fieldText(tester).length, 10000);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_kTextKey)?.length, 10000);
  });

  testWidgets('a pasted social link goes to the link import, not the text '
      'parser', (tester) async {
    const link = 'https://www.tiktok.com/@kock/video/7300000000000000000';
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) async => ImportManagerResult.failure('nej'));

    await importText(tester, link);

    verify(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).called(1);
    verifyNever(() => mockVm.parseText());
  });

  testWidgets('a text that needs AI asks, and a yes reads it again', (
    tester,
  ) async {
    AiNotRead? reason;
    when(() => mockVm.inputText).thenReturn(_recipeText);
    when(() => mockVm.aiNotRead).thenAnswer((_) => reason);
    when(() => mockVm.parseText()).thenAnswer((_) async {
      reason = AiNotRead.consentMissing;
      return false;
    });
    when(() => mockVm.readWithAi()).thenAnswer((_) async {
      reason = null;
      return false;
    });
    await importText(tester, _recipeText);

    await tester.tap(find.text('Ja, läs texten'));
    await tester.pumpAndSettle();

    verify(() => mockVm.readWithAi()).called(1);
    verifyNever(() => mockVm.goOnWithoutAi());
    expect(find.text('Vill du att AI läser texten?'), findsNothing);
  });

  testWidgets('a shared text asks on arrival, and a no keeps what the rules '
      'read', (tester) async {
    AiNotRead? reason;
    when(() => mockVm.aiNotRead).thenAnswer((_) => reason);
    when(() => mockVm.parseText()).thenAnswer((_) async {
      reason = AiNotRead.consentMissing;
      return false;
    });
    when(() => mockVm.goOnWithoutAi()).thenAnswer((_) {
      reason = null;
      return true;
    });
    await pumpImportBox(
      tester,
      SmartImportView.fromRouteArguments(
        const SmartImportRouteArgs(
          'Pannkakor och mjölk',
          sourceUrl: 'https://exempel.se/r',
        ),
      ),
    );
    expect(find.text('Vill du att AI läser texten?'), findsOneWidget);

    await tester.tap(find.text('Nej tack'));
    await tester.pumpAndSettle();

    verify(() => mockVm.goOnWithoutAi()).called(1);
    verifyNever(() => mockVm.readWithAi());
  });

  testWidgets(
    'a shared recipe text keeps the link it came with as its source',
    (tester) async {
      const link = 'https://www.ica.se/recept/pannkakor-1/';

      await pumpImportBox(
        tester,
        SmartImportView.fromRouteArguments(
          const SmartImportRouteArgs(_recipeText, sourceUrl: link),
        ),
      );

      expect(find.textContaining('ica.se'), findsWidgets);
      verify(
        () => mockVm.updateTextAndSource(_recipeText, sourceUrl: link),
      ).called(1);
      verify(() => mockVm.parseText()).called(1);
    },
  );
}
