/// BUT-2175 · the recipe form's draft question (
/// TR::FLOW::08::utkast::aterupptagning and ::slang-raderar).
///
/// The real RecipeDraftRecoveryHandler, DraftRecoveryDialog and
/// RecipeFormAutoSaveManager run; the view model is a thin fake that hands
/// the draft calls to that manager, and SharedPreferences is the mocked
/// platform edge.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_auto_save_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/recipe/recipe_draft_recovery_handler.dart';

import '../../infrastructure/factories/recipe_factory.dart';

final _sv = AppLocalizationsSv();

class _Form extends Fake with ChangeNotifier implements RecipeFormViewModel {
  _Form(
    this.drafts, {
    this.isEditing = false,
    this.startedFromTemplate = false,
  });

  final RecipeFormAutoSaveManager drafts;
  final restored = <String>[];

  @override
  final bool isEditing;

  @override
  final bool startedFromTemplate;

  @override
  Future<List<DraftMetadata>> getAvailableDrafts() =>
      drafts.getAvailableDrafts();

  @override
  Future<void> discardDrafts(Iterable<String> draftIds) async {
    for (final id in draftIds) {
      await drafts.deleteDraft(id);
    }
  }

  @override
  Future<bool> loadFromDraft(String draftId) async {
    restored.add(draftId);
    return true;
  }

  @override
  Map<String, dynamic> serializeCurrentFormData() => {'title': 'Linsgryta'};
}

Widget _app(_Form model) => ChangeNotifierProvider<RecipeFormViewModel>.value(
  value: model,
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('sv'),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => RecipeDraftRecoveryHandler.checkAndShowDraftRecovery(
            context,
          ),
          child: const Text('Öppna'),
        ),
      ),
    ),
  ),
);

void main() {
  late RecipeFormAutoSaveManager manager;
  late _Form form;
  late String draftId;

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(
    WidgetTester tester, {
    bool isEditing = false,
    bool imported = false,
  }) async {
    await tester.runAsync(() async {
      final editor = RecipeFormAutoSaveManager(ownerIdProvider: () => 'anna');
      editor.scheduleAutoSave(<String, dynamic>{'title': 'Linsgryta'});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      draftId = editor.currentDraftId!;
      editor.dispose();
    });
    manager = RecipeFormAutoSaveManager(ownerIdProvider: () => 'anna');
    addTearDown(manager.dispose);
    // The flags come from the real form state, so an import and a blank form
    // cannot drift from what the editor reports.
    final state = RecipeFormState(
      initialRecipe: isEditing || imported
          ? RecipeFactory.build(id: 'r1')
          : null,
      isTemplate: imported,
    );
    form = _Form(
      manager,
      isEditing: state.isEditing,
      startedFromTemplate: state.startedFromTemplate,
    );

    await tester.pumpWidget(_app(form));
    await tester.tap(find.text('Öppna'));
    await tester.pumpAndSettle();
    expect(
      find.text('Linsgryta'),
      isEditing || imported ? findsNothing : findsOneWidget,
    );
  }

  Future<List<String>> left(WidgetTester tester) async {
    final drafts = await tester.runAsync(manager.getAvailableDrafts);
    return [for (final d in drafts!) d.draftId];
  }

  group('TR::FLOW::08::utkast::aterupptagning', () {
    testWidgets('the next opening asks, and Återställ restores that draft', (
      tester,
    ) async {
      await open(tester);

      await tester.tap(find.text(_sv.draftRestore));
      await tester.pumpAndSettle();

      expect(form.restored, [draftId]);
    });

    testWidgets('Börja om closes the question and keeps the draft', (
      tester,
    ) async {
      await open(tester);

      await tester.tap(find.text(_sv.draftStartFresh));
      await tester.pumpAndSettle();

      expect(form.restored, isEmpty);
      expect(find.text(_sv.draftsDiscarded(1)), findsNothing);
      expect(await left(tester), [draftId]);
    });
  });

  group('BUT-2312 · who is offered the draft', () {
    testWidgets('a new recipe is offered the draft', (tester) async {
      await open(tester);
      expect(find.text(_sv.draftRestore), findsOneWidget);
    });

    testWidgets('editing a saved recipe is not asked, and keeps the draft', (
      tester,
    ) async {
      await open(tester, isEditing: true);

      expect(find.text(_sv.draftRestore), findsNothing);
      expect(await left(tester), [draftId]);
    });

    // A restore would replace the imported recipe with the old draft.
    testWidgets('a form opened with an import is not asked, and the next blank '
        'form still is', (tester) async {
      await open(tester, imported: true);

      expect(find.text(_sv.draftRestore), findsNothing);
      expect(form.restored, isEmpty);
      expect(await left(tester), [draftId]);

      form = _Form(manager);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(form));
      await tester.tap(find.text('Öppna'));
      await tester.pumpAndSettle();

      expect(find.text(_sv.draftRestore), findsOneWidget);
    });
  });

  group('TR::FLOW::08::utkast::slang-raderar', () {
    testWidgets('Släng deletes the draft once the undo window has closed', (
      tester,
    ) async {
      await open(tester);

      await tester.tap(find.text(_sv.draftDiscard));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(_sv.draftsDiscarded(1)), findsOneWidget);

      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();

      expect(form.restored, isEmpty);
      expect(await left(tester), isEmpty);
    });

    testWidgets('Ångra after Släng keeps the draft', (tester) async {
      await open(tester);

      await tester.tap(find.text(_sv.draftDiscard));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(_sv.commonUndo));
      await tester.pumpAndSettle();

      expect(await left(tester), [draftId]);
    });
  });
}
