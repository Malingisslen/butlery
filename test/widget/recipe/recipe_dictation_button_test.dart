/// "Tala in" beside the ingredient and step headings: what is said lands in
/// the matching list after what is written, the snackbar says what happened,
/// and Ångra takes back exactly those rows.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/core/utils/os_permission_helper.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_dictation_button.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

class _FakeVoice extends Fake implements VoiceCaptureService {
  _FakeVoice(this.transcript);
  final String? transcript;

  @override
  Future<bool> prepareModel() async => true;

  @override
  Future<bool> startRecording({
    void Function()? onAutoStopped,
    Duration? maxDuration,
  }) async => true;

  @override
  Future<String?> stopAndTranscribe() async => transcript;

  @override
  Future<void> cancelRecording() async {}
}

class _Granted implements PermissionGateway {
  @override
  Future<PermissionStatus> checkStatus(Permission permission) async =>
      PermissionStatus.granted;

  @override
  Future<PermissionStatus> request(Permission permission) async =>
      PermissionStatus.granted;

  @override
  Future<bool> openSettings() async => true;
}

void main() {
  late RecipeFormViewModel vm;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.reset();
    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    final recipes = MockUnifiedRecipeService();
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    vm = RecipeFormViewModel(recipeService: recipes);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  Future<void> speak(
    WidgetTester tester,
    RecipeDictationPart part,
    String? transcript,
  ) async {
    if (GetIt.instance.isRegistered<VoiceCaptureService>()) {
      await GetIt.instance.unregister<VoiceCaptureService>();
    }
    GetIt.instance.registerSingleton<VoiceCaptureService>(
      _FakeVoice(transcript),
    );
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(
          body: RecipeDictationButton(
            viewModel: vm,
            part: part,
            permissionGateway: _Granted(),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
  }

  // The editor's draft autosave arms timers on every edit; the binding
  // refuses a test that ends with one pending, so the form is disposed
  // inside the test body.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    vm.dispose();
  }

  List<String> filled(List<String> rows) =>
      rows.where((r) => r.isNotEmpty).toList();

  testWidgets('ingredients: transcript lands in the ingredient list, Ångra '
      'takes it back', (tester) async {
    await speak(
      tester,
      RecipeDictationPart.ingredients,
      'tre ägg och två dl mjölk',
    );

    expect(filled(vm.ingredients), ['tre ägg', 'två dl mjölk']);
    expect(filled(vm.instructions), isEmpty);
    expect(find.text('Det du sa är tillagt'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    expect(filled(vm.ingredients), isEmpty);
    await finish(tester);
  });

  testWidgets('steps: transcript lands in the step list only', (tester) async {
    await speak(tester, RecipeDictationPart.steps, 'Vispa ihop. Stek i smör.');

    expect(filled(vm.instructions), ['Vispa ihop.', 'Stek i smör.']);
    expect(filled(vm.ingredients), isEmpty);
    await finish(tester);
  });

  testWidgets('nothing usable heard says so and offers no Ångra', (
    tester,
  ) async {
    await speak(tester, RecipeDictationPart.ingredients, '   ');

    expect(find.text('Vi hörde inget att lägga till'), findsOneWidget);
    expect(find.text('Ångra'), findsNothing);
    expect(filled(vm.ingredients), isEmpty);
    expect(find.byIcon(ButleryIcons.mic), findsOneWidget);
    await finish(tester);
  });

  group('title', () {
    late TextEditingController controller;

    setUp(() => controller = TextEditingController());
    tearDown(() => controller.dispose());

    Future<void> speakTitle(WidgetTester tester, String? transcript) async {
      if (GetIt.instance.isRegistered<VoiceCaptureService>()) {
        await GetIt.instance.unregister<VoiceCaptureService>();
      }
      GetIt.instance.registerSingleton<VoiceCaptureService>(
        _FakeVoice(transcript),
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Scaffold(
            body: RecipeTitleDictationButton(
              viewModel: vm,
              controller: controller,
              permissionGateway: _Granted(),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(IconButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(IconButton));
      await tester.pumpAndSettle();
    }

    testWidgets('the spoken name replaces the title without its full stop, '
        'and Ångra puts the earlier one back', (tester) async {
      vm.setTitle('Gammal titel');
      controller.text = 'Gammal titel';

      await speakTitle(tester, 'Mormors köttbullar.');

      expect(vm.title, 'Mormors köttbullar');
      expect(controller.text, 'Mormors köttbullar');
      expect(find.text('Titeln är ändrad'), findsOneWidget);

      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(vm.title, 'Gammal titel');
      expect(controller.text, 'Gammal titel');
      await finish(tester);
    });

    testWidgets('nothing usable heard leaves the title alone', (tester) async {
      vm.setTitle('Kvar');
      controller.text = 'Kvar';

      await speakTitle(tester, ' . ');

      expect(vm.title, 'Kvar');
      expect(controller.text, 'Kvar');
      expect(find.text('Vi hörde inget att lägga till'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('the microphone is named for the title', (tester) async {
      await speakTitle(tester, null);
      // A failed transcription is a quiet notice, never a changed title.
      expect(vm.title, isEmpty);
      expect(find.bySemanticsLabel('Tala in titel'), findsOneWidget);
      await finish(tester);
    });
  });
}
