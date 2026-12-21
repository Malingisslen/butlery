// "Tala in" opens the one recipe form: a microphone in the title, the
// ingredient and the step fields, and none of them starts by itself.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/core/router/modules/extraction_deferred_module.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/views/recipe_form_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/helpers/image_upload_service_from_get_it.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';

class _CountingVoice extends Fake implements VoiceCaptureService {
  int starts = 0;

  @override
  Future<bool> prepareModel() async => true;

  @override
  Future<bool> startRecording({
    void Function()? onAutoStopped,
    Duration? maxDuration,
  }) async {
    starts++;
    return true;
  }

  @override
  Future<void> cancelRecording() async {}
}

void main() {
  late _CountingVoice voice;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    SharedPreferences.setMockInitialValues({});
    TestServiceLocator.registerMock<AuthService>(
      MockFactory.createAuthService(
        isAuthenticated: true,
        userId: 'test-user-123',
      ),
    );
    TestServiceLocator.registerMock<PermissionService>(
      MockFactory.createPermissionService(currentUserId: 'test-user-123'),
    );
    TestServiceLocator.registerMock<SocialRecipeService>(
      MockFactory.createSocialRecipeService(),
    );
    TestServiceLocator.registerFactory<CollaborativeStatusViewModel>(
      () => CollaborativeStatusViewModel(),
    );
    TestServiceLocator.registerMock<ImageUploadService>(
      imageUploadServiceFromGetIt(),
    );
    final tags = mocks.MockPersonalTagService();
    TestServiceLocator.registerMock<PersonalTagService>(tags);
    TestServiceLocator.registerFactory<PersonalTagViewModel>(
      () => PersonalTagViewModel(service: tags),
    );
    voice = _CountingVoice();
    if (GetIt.instance.isRegistered<VoiceCaptureService>()) {
      await GetIt.instance.unregister<VoiceCaptureService>();
    }
    GetIt.instance.registerSingleton<VoiceCaptureService>(voice);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<void> pumpForm(WidgetTester tester, Widget form) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(child: form, wrapInScaffold: false),
    );
    await tester.pumpAndSettle();
  }

  test('the router maps Routes.voiceImport to the Tala in form', () {
    // generateRoute reads Firebase in a static, so the mapping is pinned on
    // the source instead of through a built route.
    final source = File('lib/core/router/app_router.dart').readAsStringSync();
    expect(
      RegExp(
        r'case Routes\.voiceImport:\s*return _buildRoute\(\s*'
        r'ManualEntryRoute\.voicePage\(\)',
      ).hasMatch(source),
      isTrue,
    );
  });

  testWidgets('the Tala in page opens the one form in the voice entry', (
    tester,
  ) async {
    final page = ManualEntryRoute.voicePage();

    expect(page.entry, RecipeFormEntry.voice);
    expect(page.recipe, isNull);

    // The route is not the old screen's deferred library any more.
    expect(
      ExtractionDeferredModule().handledRoutes,
      isNot(contains(Routes.voiceImport)),
    );
    await pumpForm(tester, page);
    expect(find.byType(RecipeFormView), findsOneWidget);
  });

  testWidgets('the Tala in entry has a title, a hint and a microphone in the '
      'title, the ingredients and the steps', (tester) async {
    await pumpForm(tester, ManualEntryRoute.voicePage());

    expect(find.text('Tala in recept'), findsOneWidget);
    expect(
      find.text(
        'Tryck på mikrofonen vid varje del och säg vad som ska stå där',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(ButleryIcons.mic), findsNWidgets(3));
    expect(find.bySemanticsLabel('Tala in titel'), findsOneWidget);
    expect(find.bySemanticsLabel('Tala in ingredienser'), findsOneWidget);
    expect(find.bySemanticsLabel('Tala in steg'), findsOneWidget);
  });

  testWidgets('no microphone starts before it is tapped', (tester) async {
    await pumpForm(tester, ManualEntryRoute.voicePage());
    await tester.pump(const Duration(seconds: 2));

    expect(voice.starts, 0);
    expect(find.byIcon(ButleryIcons.stop), findsNothing);
  });

  testWidgets('writing a new recipe by hand keeps two microphones and no '
      'hint', (tester) async {
    await pumpForm(tester, const SkrivSjalvReceptView());

    expect(find.byIcon(ButleryIcons.mic), findsNWidgets(2));
    expect(find.bySemanticsLabel('Tala in titel'), findsNothing);
    expect(find.text('Skriv nytt recept'), findsOneWidget);
    expect(
      find.text(
        'Tryck på mikrofonen vid varje del och säg vad som ska stå där',
      ),
      findsNothing,
    );
  });
}
