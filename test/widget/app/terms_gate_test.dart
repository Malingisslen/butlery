/// Raised terms close the app until they are accepted (Malin 2026-12-24,
/// "Nej, godkänn för att fortsätta"): the page is left by accepting, signing
/// out or deleting the account, and by nothing else.
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show User, UserMetadata;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/app/auth/auth_wrapper.dart';
import 'package:butlery/app/auth/terms_gate.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/account/pending_retention_notice_store.dart';
import 'package:butlery/services/auth/sign_out_guard.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/profile/profile_viewmodel.dart';
import 'package:butlery/views/auth_view.dart';
import 'package:butlery/views/legal/community_guidelines_view.dart';
import 'package:butlery/views/legal/privacy_policy_view.dart';
import 'package:butlery/views/legal/terms_of_service_view.dart';
import 'package:butlery/views/auth/post_sign_in_navigation.dart';
import 'package:butlery/views/auth/provider_terms_view.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';
import 'package:butlery/widgets/consent/terms_renewal_page.dart';

class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
  @override
  String? get email => '$uid@example.se';
  @override
  bool get emailVerified => true;
  @override
  bool get isAnonymous => false;
  @override
  UserMetadata get metadata => UserMetadata(0, 0);
}

/// Who is signed in, for the auth service and the user service alike.
class _Session extends ChangeNotifier {
  String? uid = 'anna';
  bool termsPending = false;
  bool onboarded = true;
  bool signOutFails = false;
  int signOuts = 0;

  void signIn(String? next) {
    uid = next;
    notifyListeners();
  }
}

class _Users extends Fake implements UserService {
  _Users(this.session);
  final _Session session;

  @override
  void addListener(VoidCallback listener) => session.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      session.removeListener(listener);
  @override
  String? get currentUserId => session.uid;
  @override
  bool get termsPending => session.termsPending;
  @override
  bool get hasError => false;
  @override
  UserProfile? get currentUserProfile => session.uid == null
      ? null
      : UserProfile(
          uid: session.uid!,
          displayName: 'Anna',
          email: 'anna@example.se',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
          hasCompletedOnboarding: session.onboarded,
        );
}

class _Auth extends Fake implements AuthService {
  _Auth(this.session);
  final _Session session;

  @override
  void addListener(VoidCallback listener) => session.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      session.removeListener(listener);
  @override
  User? get currentUser => session.uid == null ? null : _User(session.uid!);
  @override
  String? get currentUserId => session.uid;
  @override
  bool get isAuthenticated => session.uid != null;
  @override
  String? get providerFirstName => null;
  @override
  bool get providerAccountCreatedHere => true;
  @override
  Never? takeFailedProviderLink() => null;
}

class _Profile extends Fake implements ProfileViewModel {
  _Profile(this.session);
  final _Session session;

  @override
  Future<void> logout() async {
    session.signOuts++;
    // AuthService.signOut keeps its error to itself.
    if (!session.signOutFails) session.signIn(null);
  }
}

class _Deletion extends Fake implements AccountDeletionService {
  DateTime? scheduled;

  @override
  Future<DateTime?> scheduledDeletionAt() async => scheduled;
}

class _Reports extends Fake implements ReportService {
  @override
  Future<OwnReportStatus> ownReportStatus() async => OwnReportStatus.none;
}

class _NothingQueued implements PendingChangesSource {
  @override
  Future<PendingChanges> read(String userId) async => PendingChanges.none;
  @override
  Future<void> discard(String userId) async {}
}

class _Module implements DIModule {
  _Module(this.session, this.deletion);
  final _Session session;
  final _Deletion deletion;

  @override
  String get name => 'TermsGateTestModule';
  @override
  List<Type> get dependencies => const [];
  @override
  List<Type> get provides => const [
    AuthService,
    UserService,
    ProfileViewModel,
    AccountDeletionService,
    ReportService,
    PendingRetentionNoticeStore,
  ];
  @override
  Future<void> configure(GetIt container) async {
    container
      ..registerSingleton<AuthService>(_Auth(session))
      ..registerSingleton<UserService>(_Users(session))
      ..registerSingleton<ProfileViewModel>(_Profile(session))
      ..registerSingleton<AccountDeletionService>(deletion)
      ..registerSingleton<ReportService>(_Reports())
      ..registerSingleton<PendingRetentionNoticeStore>(
        PendingRetentionNoticeStore(),
      );
  }

  @override
  Future<void> initialize() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Stands for the import page: its work starts once, when it opens.
class _Import extends StatefulWidget {
  const _Import(this.recipe);
  final Future<String> recipe;

  @override
  State<_Import> createState() => _ImportState();
}

class _ImportState extends State<_Import> {
  String shown = 'läser';

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.recipe.then((title) {
        if (mounted) setState(() => shown = title);
      }),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: Text(shown));
}

/// Stands where the app's own observer does: added before MaterialApp's.
class _Back with WidgetsBindingObserver {
  _Back(this.gate);
  final GlobalKey<TermsGateState> gate;

  @override
  Future<bool> didPopRoute() async =>
      await gate.currentState?.handleBack() ?? false;
}

void main() {
  late _Session session;
  late _Deletion deletion;
  late GlobalKey<NavigatorState> appNavigator;
  late GlobalKey<TermsGateState> gate;
  late Future<bool> Function() needs;
  late Future<void> Function(String uid) accept;
  late List<String> accepted;
  late int checks;

  final page = find.byType(TermsRenewalPage);
  final yes = find.byKey(const ValueKey('termsRenewal.accept'));
  final read = find.byKey(const ValueKey('termsRenewal.read'));
  final signOut = find.byKey(const ValueKey('termsRenewal.signOut'));
  final delete = find.byKey(const ValueKey('termsRenewal.delete'));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    session = _Session();
    deletion = _Deletion();
    appNavigator = GlobalKey();
    gate = GlobalKey();
    accepted = [];
    checks = 0;
    needs = () async => true;
    accept = (uid) async => accepted.add(uid);

    final menu = AuthWrapper.mainMenuBuilder;
    AuthWrapper.mainMenuBuilder = (_) => const Scaffold(body: Text('hem'));
    addTearDown(() => AuthWrapper.mainMenuBuilder = menu);

    final guard = AuthActionHandler.guardFactory;
    AuthActionHandler.guardFactory = () =>
        SignOutGuard(authService: _Auth(session), source: _NothingQueued());
    addTearDown(() => AuthActionHandler.guardFactory = guard);

    final container = DIContainer();
    await container.reset();
    container.registerModule(_Module(session, deletion));
    await container.initialize();
    ServiceLocator.initialize(container);
    addTearDown(() => DIContainer().reset());
  });

  Widget app({Widget home = const AuthWrapper()}) => MaterialApp(
    navigatorKey: appNavigator,
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    home: home,
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => Scaffold(body: Text('route ${settings.name}')),
    ),
    builder: (context, child) => TermsGate(
      key: gate,
      user: () => _Users(session),
      needsAcceptance: () {
        checks++;
        return needs();
      },
      acceptTerms: (uid) => accept(uid),
      appNavigator: appNavigator,
      child: child!,
    ),
  );

  Future<void> start(
    WidgetTester tester, {
    Widget home = const AuthWrapper(),
  }) async {
    final back = _Back(gate);
    tester.binding.addObserver(back);
    addTearDown(() => tester.binding.removeObserver(back));
    await tester.pumpWidget(app(home: home));
    await tester.pumpAndSettle();
  }

  group('who is asked', () {
    testWidgets('someone without the current terms, instead of the app', (
      tester,
    ) async {
      await start(tester);

      expect(page, findsOneWidget);
      expect(find.text('hem'), findsNothing);
      expect(
        find.text('Vi har uppdaterat våra användarvillkor'),
        findsOneWidget,
      );
      expect(find.text('Senare'), findsNothing);
    });

    testWidgets('not someone who has accepted them', (tester) async {
      needs = () async => false;
      await start(tester);

      expect(page, findsNothing);
      expect(find.text('hem'), findsOneWidget);
    });

    testWidgets('not someone whose answer could not be read', (tester) async {
      needs = () async => throw StateError('no connection');
      await start(tester);

      expect(page, findsNothing);
      expect(find.text('hem'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('not an account waiting for deletion', (
      tester,
    ) async {
      deletion.scheduled = DateTime(2027);
      // The deletion screen itself needs services this test leaves out.
      await start(tester);
      tester.takeException();

      expect(checks, 0);
      expect(page, findsNothing);
    });

    testWidgets('not a new Google or Apple account on its own terms page', (
      tester,
    ) async {
      session.termsPending = true;
      await start(tester);

      expect(find.byType(ProviderTermsView), findsOneWidget);
      expect(checks, 0);
      expect(page, findsNothing);
    });

    testWidgets('not a new account in the introduction', (tester) async {
      session.onboarded = false;
      await tester.pumpWidget(app());
      await tester.pump();
      await tester.pump();
      tester.takeException();

      expect(checks, 0);
      expect(page, findsNothing);
    });

    testWidgets('someone who signs in later in the same session', (
      tester,
    ) async {
      needs = () async => false;
      await start(tester);
      expect(page, findsNothing);

      needs = () async => true;
      session.signIn('bertil');
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(accepted, ['bertil']);
    });

    testWidgets('nobody, when the person left during the check', (
      tester,
    ) async {
      final answer = Completer<bool>();
      needs = () => answer.future;
      await start(tester);
      needs = () async => false;
      session.signIn('bertil');
      await tester.pumpAndSettle();
      answer.complete(true);
      await tester.pumpAndSettle();

      expect(page, findsNothing);
    });
  });

  group('accepting', () {
    testWidgets('is saved for the person asked and opens the app', (
      tester,
    ) async {
      await start(tester);
      await tester.tap(yes);
      await tester.pumpAndSettle();

      expect(accepted, ['anna']);
      expect(page, findsNothing);
      expect(find.text('hem'), findsOneWidget);
    });

    testWidgets('that was not saved says so and keeps the app closed', (
      tester,
    ) async {
      accept = (_) async => throw Exception('refused');
      await start(tester);
      await tester.tap(yes);
      await tester.pumpAndSettle();

      expect(page, findsOneWidget);
      expect(find.text('hem'), findsNothing);
      expect(
        find.text('Godkännandet kunde inte sparas. Försök igen.'),
        findsOneWidget,
      );

      accept = (uid) async => accepted.add(uid);
      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(accepted, ['anna']);
      expect(page, findsNothing);
    });

    testWidgets('keeps the app closed until the save is done', (tester) async {
      final saved = Completer<void>();
      accept = (_) => saved.future;
      await start(tester);
      await tester.tap(yes);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(signOut);
      await tester.pump(const Duration(seconds: 1));

      expect(page, findsOneWidget);
      expect(find.text('hem'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);

      saved.complete();
      await tester.pumpAndSettle();
      expect(find.text('hem'), findsOneWidget);
    });
  });

  testWidgets('a yes saved late does not open the app for the next person', (
    tester,
  ) async {
    final saved = Completer<void>();
    accept = (_) => saved.future;
    await start(tester);
    await tester.tap(yes);
    await tester.pump();
    session.signIn('bertil');
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);

    saved.complete();
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    expect(gate.currentState!.isBlocking, isTrue);
  });

  group('that a backup code switched the second factor off', () {
    final notice = find.textContaining('Tvåstegsverifieringen är avstängd');
    final signIn = Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => navigateAfterSignIn(
            context,
            destination: (_) => const AuthWrapper(),
            signedInWithBackupCode: true,
          ),
          child: const Text('logga in'),
        ),
      ),
    );

    testWidgets('is still there to read after the yes', (
      tester,
    ) async {
      await start(tester, home: signIn);
      await tester.tap(find.text('logga in'));
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(find.text('hem'), findsOneWidget);
      expect(notice, findsOneWidget);
    });
  });

  group('getting past it', () {
    testWidgets('a share that started the app goes on underneath, and its '
        'recipe is there after the yes', (tester) async {
      final asked = Completer<bool>();
      final imported = Completer<String>();
      needs = () => asked.future;
      await start(tester);
      unawaited(
        appNavigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => _Import(imported.future),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('läser'), findsOneWidget);

      asked.complete(true);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      expect(find.text('läser'), findsNothing);

      imported.complete('pannkakor');
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      expect(find.text('pannkakor'), findsNothing);

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(find.text('pannkakor'), findsOneWidget);
    });

    testWidgets('a page a link opens waits underneath until the yes', (
      tester,
    ) async {
      await start(tester);
      unawaited(appNavigator.currentState!.pushNamed('/recipe/1'));
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      expect(find.text('route /recipe/1'), findsNothing);

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(find.text('route /recipe/1'), findsOneWidget);
    });

    testWidgets("Android's back leaves the app and never opens it", (
      tester,
    ) async {
      final platform = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          platform.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await start(tester);
      unawaited(appNavigator.currentState!.pushNamed('/recipe/1'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(platform, contains('SystemNavigator.pop'));
      expect(page, findsOneWidget);

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(find.text('route /recipe/1'), findsOneWidget);

      // With the page gone, back works in the app again.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('hem'), findsOneWidget);
    });

    testWidgets('Android is told the app takes its back again after the yes', (
      tester,
    ) async {
      final told = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          told.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await start(tester);
      unawaited(appNavigator.currentState!.pushNamed('/recipe/1'));
      await tester.pumpAndSettle();
      told.clear();

      await tester.tap(yes);
      await tester.pumpAndSettle();
      expect(told, isNotEmpty);
      expect(told.last, isTrue);
    });

    testWidgets('no other page opens from it', (tester) async {
      await start(tester);
      unawaited(
        Navigator.of(
          tester.element(page),
        ).pushNamed(Routes.setNewPassword, arguments: 'code'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sidan kunde inte hittas'), findsOneWidget);
    });

    testWidgets('a sign-out that failed returns to the question', (
      tester,
    ) async {
      session.signOutFails = true;
      await start(tester);
      await tester.tap(signOut);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Logga ut'),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.signOuts, 1);
      expect(session.uid, 'anna');
      expect(page, findsOneWidget);
      expect(find.byType(AuthView), findsNothing);
      expect(gate.currentState!.isBlocking, isTrue);
    });
  });

  testWidgets('the terms can be read, and back returns to the question', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(read);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(page, findsNothing);
    expect(find.byType(TermsOfServiceView), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(page, findsOneWidget);
    expect(accepted, isEmpty);
  });

  for (final (route, view) in [
    (Routes.privacyPolicy, PrivacyPolicyView),
    (Routes.communityGuidelines, CommunityGuidelinesView),
  ]) {
    testWidgets('$route, linked from the terms, opens too', (tester) async {
      await start(tester);
      unawaited(Navigator.of(tester.element(page)).pushNamed(route));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(view), findsOneWidget);
    });
  }

  group('not accepting', () {
    testWidgets('signing out leads to the sign-in page', (tester) async {
      // Not AuthWrapper: its own sign-in page needs services left out here.
      await start(
        tester,
        home: const TermsCheckpoint(uid: 'anna', child: Text('hem')),
      );
      unawaited(appNavigator.currentState!.pushNamed('/recipe/1'));
      await tester.pumpAndSettle();
      await tester.tap(signOut);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Logga ut'),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.uid, isNull);
      expect(page, findsNothing);
      expect(find.text('route ${Routes.auth}'), findsOneWidget);
      expect(appNavigator.currentState!.canPop(), isFalse);
      expect(accepted, isEmpty);
    });

    testWidgets('the account can be deleted, the data fetched first', (
      tester,
    ) async {
      await start(tester);
      await tester.tap(delete);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('accountDeletion.reason')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('accountDeletion.fetchData')),
        findsOneWidget,
      );
    });
  });

  testWidgets('the focus ring drawn at the first key leaves the nodes a web '
      'text field sits in where they are', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    final reason = find.byKey(const ValueKey('accountDeletion.reason'));
    await tester.ensureVisible(reason);
    await tester.tap(reason);
    await tester.pumpAndSettle();
    List<int> parents() {
      final ids = <int>[];
      var node = tester.getSemantics(reason).parent;
      while (node != null) {
        ids.add(node.id);
        node = node.parent;
      }
      return ids;
    }

    final before = parents();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump();
    final first = parents();
    await tester.pumpAndSettle();
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
    expect(first, before);
    expect(parents(), before);
    handle.dispose();
  });

  testWidgets('it fits a small phone at 200 % text', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester);

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(delete);
    await tester.pumpAndSettle();
    expect(delete.hitTestable(), findsOneWidget);
  });
}
