// Integritet & data under Mer: consent, export and the policy open over this
// page without closing it (it is a plain page, not a modal), the backup row
// offers download and restore in a sheet that does nothing when it is
// dismissed, and deleting the account is the red row last on the page.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/user_service.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/backup_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/views/account/consent_management_view.dart';
import 'package:butlery/views/more/privacy_area_view.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../guest/guest_test_support.dart' as guest;

class _MockBackupService extends Mock implements BackupService {}

class _MockReportService extends Mock implements ReportService {}

class _FakeFriends extends Fake implements FriendsReader {
  _FakeFriends(this._blocked);

  final Set<String> _blocked;

  @override
  Set<String> get blockedUsers => _blocked;
}

void main() {
  final sv = AppLocalizationsSv();
  late _MockBackupService backup;
  late DIContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await GetIt.instance.reset();
    ServiceLocator.reset();
    backup = _MockBackupService();
    final reports = _MockReportService();
    when(
      () => reports.ownReportStatus(),
    ).thenAnswer((_) async => OwnReportStatus.none);
    container = DIContainer();
    container.container.registerSingleton<BackupService>(backup);
    container.container.registerSingleton<ReportService>(reports);
    // Samtycken also shows the user's own allergy row.
    container.container.registerSingleton<UserService>(MockUserService());
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<List<String?>> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final pushed = <String?>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const PrivacyAreaView(),
        onGenerateRoute: (settings) {
          pushed.add(settings.name);
          return MaterialPageRoute<void>(
            builder: (_) => const SizedBox.shrink(),
            settings: settings,
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    return pushed;
  }

  testWidgets('the privacy policy row opens the policy over this page', (
    tester,
  ) async {
    final pushed = await pump(tester);

    await tester.tap(find.text(sv.profilePrivacyPolicy));
    await tester.pumpAndSettle();

    expect(pushed, [Routes.privacyPolicy]);
  });

  // The services behind consent and export are not registered here, so
  // opening fails and says so; what matters is the page is still underneath.
  testWidgets('the consent row keeps this page open', (tester) async {
    await pump(tester);

    await tester.tap(find.text(sv.settingsConsents));
    await tester.pumpAndSettle();

    expect(find.text(sv.profileConsentManagementOpenFailed), findsOneWidget);
    expect(find.byType(PrivacyAreaView), findsOneWidget);
  });

  testWidgets('Samtycken opened from here names this page as where Back '
      'leads', (tester) async {
    final consent = MockConsentService();
    when(consent.getUserConsent).thenAnswer((_) async => null);
    when(consent.needsConsentRenewal).thenAnswer((_) async => false);
    GetIt.instance.registerSingleton<ConsentService>(consent);
    await pump(tester);

    await tester.tap(find.text(sv.settingsConsents));
    await tester.pumpAndSettle();

    final bar = tester.widget<ButleryTopBar>(
      find.descendant(
        of: find.byType(ConsentManagementView),
        matching: find.byType(ButleryTopBar),
      ),
    );
    expect(bar.backTo, sv.settingsPrivacyAreaTitle);
  });

  testWidgets('Blockerade personer follows Samtycken and opens its page', (
    tester,
  ) async {
    final pushed = await pump(tester);

    final consents = tester.getTopLeft(find.text(sv.settingsConsents)).dy;
    final blocked = tester.getTopLeft(find.text(sv.settingsBlockedPeople)).dy;
    final export = tester.getTopLeft(find.text(sv.profileExportData)).dy;
    expect(blocked, greaterThan(consents));
    expect(blocked, lessThan(export));

    await tester.tap(find.text(sv.settingsBlockedPeople));
    await tester.pumpAndSettle();

    expect(pushed, [Routes.settingsBlocked]);
  });

  testWidgets('Samtycken shows how many of the five optional consents are on, '
      'Blockerade personer how many are blocked', (tester) async {
    final consent = MockConsentService();
    when(consent.getUserConsent).thenAnswer(
      (_) async => UserConsent(
        userId: 'u',
        purposes: const ConsentPurposes(
          essentialServices: true,
          dataProcessing: true,
          socialFeatures: true,
          pushNotifications: true,
        ),
        grantedAt: DateTime(2026),
        consentVersion: 'v2',
        deviceInfo: 'test',
      ),
    );
    GetIt.instance.registerSingleton<ConsentService>(consent);
    GetIt.instance.registerSingleton<FriendsReader>(
      _FakeFriends({'a', 'b', 'c'}),
    );
    await pump(tester);

    Finder valueOf(String label, String value) => find.descendant(
      of: find.widgetWithText(ButleryListRow, label),
      matching: find.text(value),
    );
    expect(
      valueOf(sv.settingsConsents, sv.settingsConsentsCount(2)),
      findsOneWidget,
    );
    expect(valueOf(sv.settingsBlockedPeople, '3'), findsOneWidget);
    // One read for the count; the cached service serves the page after.
    verify(consent.getUserConsent).called(1);
  });

  testWidgets('without the services the two rows show no value', (
    tester,
  ) async {
    await pump(tester);

    expect(find.textContaining(' av 5 på'), findsNothing);
    expect(
      find.descendant(
        of: find.widgetWithText(ButleryListRow, sv.settingsBlockedPeople),
        matching: find.byType(Text),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the export row keeps this page open', (tester) async {
    await pump(tester);

    await tester.tap(find.text(sv.profileExportData));
    await tester.pumpAndSettle();

    expect(find.text(sv.profileDataExportOpenFailed), findsOneWidget);
    expect(find.byType(PrivacyAreaView), findsOneWidget);
  });

  testWidgets('the backup row opens a sheet with download and restore, and '
      'dismissing it starts neither', (tester) async {
    await pump(tester);
    expect(find.text(sv.profileDownloadBackup), findsNothing);

    await tester.tap(find.text(sv.settingsBackupTitle));
    await tester.pumpAndSettle();
    expect(find.text(sv.profileDownloadBackup), findsOneWidget);
    expect(find.text(sv.profileRestoreFromBackup), findsOneWidget);

    await tester.tapAt(const Offset(400, 20));
    await tester.pumpAndSettle();

    expect(find.text(sv.profileDownloadBackup), findsNothing);
    verifyNever(() => backup.exportToFile());
    verifyNever(() => backup.importFromFile());
  });

  testWidgets('choosing download runs the backup once the sheet is gone', (
    tester,
  ) async {
    when(() => backup.exportToFile()).thenAnswer(
      (_) async => const BackupResult(success: true, message: 'ok'),
    );
    await pump(tester);

    await tester.tap(find.text(sv.settingsBackupTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.profileDownloadBackup));
    await tester.pumpAndSettle();

    verify(() => backup.exportToFile()).called(1);
    verifyNever(() => backup.importFromFile());
    expect(find.byType(PrivacyAreaView), findsOneWidget);
  });

  testWidgets('choosing restore runs the restore once the sheet is gone', (
    tester,
  ) async {
    when(
      () => backup.importFromFile(),
    ).thenAnswer((_) async => ImportResult.cancelled());
    await pump(tester);

    await tester.tap(find.text(sv.settingsBackupTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.profileRestoreFromBackup));
    await tester.pumpAndSettle();

    verify(() => backup.importFromFile()).called(1);
    verifyNever(() => backup.exportToFile());
  });

  testWidgets('Radera konto permanent is a red row in its own section, last '
      'on the page, and opens the deletion dialog', (tester) async {
    late ColorScheme cs;
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Builder(
          builder: (context) {
            cs = Theme.of(context).colorScheme;
            return const PrivacyAreaView();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.text(sv.profileDeleteAccount);
    expect(tester.widget<Text>(row).style?.color, cs.error);
    // The policy row above it is not flagged.
    expect(
      tester.widget<Text>(find.text(sv.profilePrivacyPolicy)).style?.color,
      isNot(cs.error),
    );

    final sections = find.byType(ButleryListSection);
    final last = sections.at(tester.widgetList(sections).length - 1);
    expect(
      find.descendant(of: last, matching: row),
      findsOneWidget,
      reason: 'the delete row is in the last section',
    );
    expect(
      tester.widget<ButleryListSection>(last).rows,
      hasLength(1),
      reason: 'and that section holds nothing else',
    );
    expect(
      tester.getTopLeft(row).dy,
      greaterThan(tester.getTopLeft(find.text(sv.profilePrivacyPolicy)).dy),
    );

    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.text(sv.profileDeleteWarningTitle), findsOneWidget);
  });

  testWidgets('a guest reaches deletion here too, and gets the guest '
      'question', (tester) async {
    container.container.registerSingleton<AuthService>(
      guest.FakeAuthService(guest.FakeUser(isAnonymous: true)),
    );
    await pump(tester);

    await tester.tap(find.text(sv.profileDeleteAccount));
    await tester.pumpAndSettle();

    expect(find.text(sv.guestDeleteTitle), findsOneWidget);
    expect(find.text(sv.profileDeleteWarningTitle), findsNothing);
  });
}
