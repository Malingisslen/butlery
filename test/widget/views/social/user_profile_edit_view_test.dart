// Redigera profil draws the person in the dark profile header. A picture
// picked offline has no URL yet, so the header must show it from the device;
// before Mer del 5c the header kept showing the old picture (or initials).

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/user_profile_viewmodel.dart';
import 'package:butlery/views/social/user_profile_edit/identity_sections.dart';
import 'package:butlery/views/social/user_profile_edit_view.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/social/profile_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(ActivityEventType.values.first);
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  Future<void> pump(WidgetTester tester, {String? pendingPath}) async {
    await TestServiceLocator.initialize();
    final vm = MockFactory.createUserProfileViewModel(
      displayName: 'Malin',
      avatarUrl: 'https://img/old.jpg',
    );
    when(() => vm.isSaving).thenReturn(false);
    when(() => vm.shareActivityToFeed).thenReturn(true);
    when(() => vm.showOnlineStatus).thenReturn(true);
    when(() => vm.showNameOnSharedDishes).thenReturn(true);
    when(() => vm.isMinor).thenReturn(false);
    when(() => vm.newRecipesShowOnProfile).thenReturn(false);
    when(() => vm.isActivityEventTypeEnabled(any())).thenReturn(true);
    when(() => vm.pendingAvatarPath).thenReturn(pendingPath);
    TestServiceLocator.registerMock<UserProfileViewModel>(vm);
    TestServiceLocator.registerMock<AuthRepository>(FakeAuthRepository());
    TestServiceLocator.registerMock<UserService>(MockUserService());
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const UserProfileEditView(),
      ),
    );
    await tester.pump();
  }

  Finder inHeader(Finder finder) =>
      find.descendant(of: find.byType(ProfileHeader), matching: finder);

  testWidgets('a picture picked offline is previewed in the header', (
    tester,
  ) async {
    await pump(tester, pendingPath: '/tmp/picked-offline.jpg');

    expect(inHeader(find.byType(PendingAvatarPreview)), findsOneWidget);
    final image = tester.widget<Image>(inHeader(find.byType(Image)));
    expect(
      (image.image as FileImage).file.path,
      '/tmp/picked-offline.jpg',
    );
    expect(find.text('Sparas när du är online'), findsOneWidget);
  });

  testWidgets('without a waiting picture the header draws the stored one', (
    tester,
  ) async {
    await pump(tester);

    expect(inHeader(find.byType(PendingAvatarPreview)), findsNothing);
    final circle = tester.widget<AvatarCircle>(
      inHeader(find.byType(AvatarCircle)),
    );
    expect(circle.imageUrl, 'https://img/old.jpg');
    expect(find.text('Sparas när du är online'), findsNothing);
  });
}
