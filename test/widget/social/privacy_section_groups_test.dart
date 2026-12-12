/// The profile editor's switches sit under two headings: "Vem hittar dig" and
/// "Vad vänner ser". The test reads the rendered text and its vertical order,
/// at normal and at 200% text size.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/user_profile_viewmodel.dart';
import 'package:butlery/views/social/user_profile_edit/privacy_section.dart';

class _FakeUserService extends Fake implements UserService {
  _FakeUserService(this._profile);
  final UserProfile _profile;

  @override
  UserProfile? get currentUserProfile => _profile;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

class _FakeImagePickerService extends Fake implements ImagePickerService {}

class _FakeImageUploadService extends Fake implements ImageUploadService {}

UserProfileViewModel _buildVm() {
  final profile = UserProfile(
    uid: 'me',
    displayName: 'Malin',
    email: 'me@example.com',
    joinedAt: DateTime(2025, 1, 1),
    lastActiveAt: DateTime(2025, 1, 1),
    shareActivityToFeed: true,
  );
  GetIt.instance.registerSingleton<UserService>(_FakeUserService(profile));
  production.ServiceLocator.initialize(DIContainer());
  return UserProfileViewModel(
    _FakeUserService(profile),
    _FakeImagePickerService(),
    uploadService: _FakeImageUploadService(),
  );
}

Widget _wrap(UserProfileViewModel vm, {double textScale = 1}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(child: PrivacySettingsSection(viewModel: vm)),
  ),
);

// Headings are drawn in capitals, so match the text case-insensitively.
Finder _heading(String text) => find.byWidgetPredicate(
  (w) => w is Text && w.data?.toLowerCase() == text.toLowerCase(),
);

double _top(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  return tester.getTopLeft(finder).dy;
}

void main() {
  setUp(() async {
    await GetIt.instance.reset();
    production.ServiceLocator.reset();
  });

  tearDown(() async {
    await GetIt.instance.reset();
    production.ServiceLocator.reset();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('switches sit under their two headings at ${scale}x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrap(_buildVm(), textScale: scale));
      await tester.pump();

      final who = _top(tester, _heading('Vem hittar dig'));
      final email = _top(tester, find.text('Sökbar via e-post'));
      final search = _top(tester, find.text('Synlig i sökningar'));
      final online = _top(tester, find.text('Visa onlinestatus'));
      final friends = _top(tester, _heading('Vad vänner ser'));
      final feed = _top(
        tester,
        find.text('Visa min aktivitet i vänners flöde'),
      );
      final recipes = _top(tester, find.text('Nya recept är publika'));

      expect(who, lessThan(email));
      expect(who, lessThan(search));
      expect(who, lessThan(online));
      expect([email, search, online].every((y) => y < friends), isTrue);
      expect(friends, lessThan(feed));
      expect(friends, lessThan(recipes));
      expect(tester.takeException(), isNull);
    });
  }
}
