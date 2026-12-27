// BUT-2723: a new account whose age check the server did not answer sat on the
// birth-year step with "Det gick inte att slutföra" and no way out. Signing out
// is offered after such a failure, and leaves the account as it is. A guest is
// asked first, since a guest cannot sign back in (BUT-2727).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/onboarding/onboarding_view.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/guest/guest_erasure.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockAge extends Mock implements AgeVerificationService {}

class _MockAuth extends Mock implements AuthService {}

class _User extends FakeUser {
  _User({required this.isAnonymous}) : super(uid: 'u1');

  @override
  final bool isAnonymous;
}

final _sv = AppLocalizationsSv();

const _signOut = ValueKey('onboarding.signOut');
const _next = ValueKey('onboarding.next');

void main() {
  late _MockAge age;
  late _MockAuth auth;
  var serverAnswers = false;

  setUp(() async {
    await GetIt.instance.reset();
    serverAnswers = false;
    age = _MockAge();
    when(() => age.verifyAge(any())).thenAnswer((_) async {
      if (!serverAnswers) throw StateError('App Check refused');
      return const AgeVerificationResult(compliant: true, isMinor: false);
    });
    auth = _MockAuth();
    when(() => auth.currentUser).thenReturn(_User(isAnonymous: false));
    when(() => auth.currentUserId).thenReturn('u1');
    when(() => auth.hasError).thenReturn(false);
    when(() => auth.signOut()).thenAnswer((_) async {});
    GetIt.instance
      ..registerFactory<OnboardingViewModel>(() => OnboardingViewModel())
      ..registerSingleton<AgeVerificationService>(age)
      ..registerSingleton<AuthService>(auth);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  OnboardingViewModel vmOf(WidgetTester tester) =>
      Provider.of<OnboardingViewModel>(
        tester.element(find.byType(Scaffold).first),
        listen: false,
      );

  Future<void> pressNextOnBirthYear(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(),
      ),
    );
    await tester.pumpAndSettle();
    vmOf(tester).setBirthYear(1990);
    await tester.pumpAndSettle();
    expect(find.byKey(_signOut), findsNothing);
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();
  }

  testWidgets('a failed age check offers a sign-out that deletes nothing and '
      'stays on the step', (tester) async {
    await pressNextOnBirthYear(tester);

    expect(vmOf(tester).currentPage, 0);
    expect(find.text('Logga ut'), findsOneWidget);

    await tester.tap(find.byKey(_signOut));
    await tester.pumpAndSettle();

    verify(() => auth.signOut()).called(1);
    verifyNever(() => auth.deleteCurrentAuthUser());
    expect(find.textContaining('Det gick inte att slutföra'), findsNothing);
    expect(vmOf(tester).currentPage, 0);
  });

  testWidgets('a sign-out that failed says so', (tester) async {
    await pressNextOnBirthYear(tester);
    when(() => auth.hasError).thenReturn(true);

    await tester.tap(find.byKey(_signOut));
    await tester.pumpAndSettle();

    expect(find.textContaining('Kunde inte logga ut'), findsOneWidget);
    expect(find.byKey(_signOut), findsOneWidget);
  });

  testWidgets('the offer goes once the age check goes through', (tester) async {
    await pressNextOnBirthYear(tester);
    expect(find.byKey(_signOut), findsOneWidget);

    serverAnswers = true;
    // The failure message lies over Nästa until it is closed.
    await tester.tap(find.text('Stäng'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();

    expect(vmOf(tester).currentPage, 1);
    expect(find.byKey(_signOut), findsNothing);
  });

  group('a guest, who cannot sign back in,', () {
    final defaultErase = GuestErasure.erase;
    late List<(String, Duration?)> erasures;
    var erased = true;

    setUp(() {
      erasures = [];
      erased = true;
      when(() => auth.currentUser).thenReturn(_User(isAnonymous: true));
      GuestErasure.erase = (reason, timeout) async {
        erasures.add((reason, timeout));
        // The real erasure signs out once the server has answered.
        if (erased) when(() => auth.currentUser).thenReturn(null);
        return {'cfCompleted': erased};
      };
    });

    tearDown(() => GuestErasure.erase = defaultErase);

    // Logga ut draws the plate line behind the questions, so nothing settles.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.tap(
        find.descendant(
          of: find.byType(DestructiveConfirmationDialog),
          matching: find.text(text),
        ),
      );
      await settle(tester);
    }

    testWidgets('is told what is lost, and Avbryt loses nothing', (
      tester,
    ) async {
      // An error left from before must not read as a failed sign-out.
      when(() => auth.hasError).thenReturn(true);
      await pressNextOnBirthYear(tester);

      await tester.tap(find.byKey(_signOut));
      await settle(tester);
      expect(find.text(_sv.guestLogoutBody), findsOneWidget);
      expect(find.text(_sv.deleteActionIrreversible), findsOneWidget);
      await tapText(tester, _sv.commonCancel);

      expect(erasures, isEmpty);
      verifyNever(() => auth.signOut());
      expect(find.textContaining(_sv.errorCouldNotLogOut), findsNothing);
      expect(find.byKey(_signOut), findsOneWidget);
    });

    testWidgets('is erased by the server after a yes, in bounded time', (
      tester,
    ) async {
      await pressNextOnBirthYear(tester);

      await tester.tap(find.byKey(_signOut));
      await settle(tester);
      await tapText(tester, _sv.guestLogoutConfirm);

      expect(erasures, [
        ('guest_sign_out', AccountDeletionService.stuckGuestTimeout),
      ]);
      expect(find.text(_sv.guestLogoutAnywayBody), findsNothing);
      verifyNever(() => auth.signOut());
    });

    testWidgets('is signed out after a second yes when the server does not '
        'answer the erasure', (tester) async {
      erased = false;
      await pressNextOnBirthYear(tester);

      await tester.tap(find.byKey(_signOut));
      await settle(tester);
      await tapText(tester, _sv.guestLogoutConfirm);

      expect(find.text(_sv.guestLogoutAnywayBody), findsOneWidget);
      expect(find.text(_sv.guestEraseFailed), findsNothing);
      verifyNever(() => auth.signOut());

      await tapText(tester, _sv.profileLogout);
      verify(() => auth.signOut()).called(1);
    });

    testWidgets('stays signed in on Avbryt at the second question', (
      tester,
    ) async {
      erased = false;
      await pressNextOnBirthYear(tester);

      await tester.tap(find.byKey(_signOut));
      await settle(tester);
      await tapText(tester, _sv.guestLogoutConfirm);
      await tapText(tester, _sv.commonCancel);

      verifyNever(() => auth.signOut());
      expect(find.byKey(_signOut), findsOneWidget);
    });
  });

  testWidgets('a failed skip offers it too, until the step is left', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(initialPage: 1),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_signOut), findsNothing);

    // No UserService is registered, so the completion fails.
    await tester.tap(find.text('Hoppa över'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(ButleryDialog),
        matching: find.text('Hoppa över'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_signOut), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding.back')));
    await tester.pumpAndSettle();
    expect(find.byKey(_signOut), findsNothing);
  });
}
