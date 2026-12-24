/// BUT-2484: a social post that gave no recipe ends on a page with four other
/// ways to it.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:butlery/widgets/common/source_url_display.dart';

import '../infrastructure/di/test_service_locator.dart';

class _MockImportManager extends Mock implements ImportManager {}

class _MockUserService extends Mock implements UserService {}

class _MockTextImport extends Mock implements TextImportViewModel {}

class _Connectivity extends ChangeNotifier
    implements ConnectivityMonitoringService {
  bool online = true;

  @override
  bool get isConnectedToInternet => online;

  void set(bool value) {
    online = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Launcher extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  final launched = <String>[];
  bool succeeds = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return succeeds;
  }
}

const _post = 'https://www.instagram.com/p/abc/';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockImportManager manager;
  late _Connectivity connectivity;
  late _Launcher launcher;
  late UrlLauncherPlatform launcherBefore;
  late String? Function() ownerBefore;
  late List<RouteSettings> pushed;
  String? clipboard;
  final jobs = <BackgroundImport>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': clipboard ?? ''};
          }
          if (call.method == 'Clipboard.hasStrings') {
            return <String, dynamic>{'value': false};
          }
          return null;
        });
    ownerBefore = AutoSaveManager.defaultOwnerIdProvider;
    AutoSaveManager.defaultOwnerIdProvider = () => 'uid-1';
    launcherBefore = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher = _Launcher();

    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    connectivity = _Connectivity();
    TestServiceLocator.registerMock<ConnectivityMonitoringService>(
      connectivity,
    );
    manager = _MockImportManager();
    TestServiceLocator.registerMock<ImportManager>(manager);
    final userService = _MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    TestServiceLocator.registerMock<UserService>(userService);
    when(
      () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer(
      (_) async => ImportManagerResult.assistance(
        extractedText: '',
        sourceUrl: _post,
      ),
    );
    pushed = [];
  });

  tearDown(() async {
    for (final job in jobs) {
      job.dispose();
    }
    jobs.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    AutoSaveManager.defaultOwnerIdProvider = ownerBefore;
    UrlLauncherPlatform.instance = launcherBefore;
    await TestServiceLocator.reset();
    prod_locator.ServiceLocator.reset();
  });

  /// The app's own import, as a new app start makes it.
  void newAppSession() {
    final job = BackgroundImport(
      createViewModel: () => SmartImportViewModel(importManager: manager),
    );
    jobs.add(job);
    TestServiceLocator.registerSingleton<BackgroundImport>(job);
  }

  Future<void> openBox(WidgetTester tester, {String? text}) async {
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: SmartImportView(initialText: text),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('photo import')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> importPost(WidgetTester tester) async {
    newAppSession();
    await openBox(tester, text: _post);
    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pumpAndSettle();
    expect(find.text('Receptet står inte i inlägget'), findsOneWidget);
  }

  Future<void> tapRow(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  int fetches() => verify(
    () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
  ).callCount;

  testWidgets('the page replaces the old dialog', (tester) async {
    await importPost(tester);

    expect(find.text('Inget recept att läsa'), findsNothing);
    expect(find.text('Öppna inlägget i Instagram'), findsOneWidget);
  });

  testWidgets('a screenshot goes to the photo import with the post', (
    tester,
  ) async {
    await importPost(tester);
    expect(AwaitedScreenshot.videoUrl, _post);

    await tapRow(tester, 'post-pick-screenshot');

    expect(pushed.single.name, Routes.photoImport);
    expect(
      (pushed.single.arguments! as PhotoContinuesImportRouteArgs).sourceUrl,
      _post,
    );
    expect(AwaitedScreenshot.videoUrl, isNull);
  });

  testWidgets('the post opens outside, and the page stays', (tester) async {
    await importPost(tester);

    await tapRow(tester, 'post-open');

    expect(launcher.launched, [_post]);
    expect(find.text('Receptet står inte i inlägget'), findsOneWidget);
  });

  testWidgets('a post that cannot be opened says so', (tester) async {
    await importPost(tester);
    launcher.succeeds = false;

    await tapRow(tester, 'post-open');

    expect(find.textContaining('Kunde inte öppna länk'), findsOneWidget);
  });

  testWidgets('pasted text is read with the post as its source', (
    tester,
  ) async {
    const caption = 'Pasta\n2 dl grädde\n1 gul lök\nKoka pastan.';
    final textImport = _MockTextImport();
    when(() => textImport.isParsing).thenReturn(false);
    when(() => textImport.inputText).thenReturn(caption);
    when(() => textImport.aiNotRead).thenReturn(null);
    when(textImport.parseText).thenAnswer((_) async => false);
    TestServiceLocator.registerMock<TextImportViewModel>(textImport);
    await importPost(tester);
    clipboard = caption;

    await tapRow(tester, 'post-paste-text');

    expect(find.text(caption), findsOneWidget);
    expect(
      tester.widget<SourceUrlDisplay>(find.byType(SourceUrlDisplay)).sourceUrl,
      _post,
    );

    await tapRow(tester, 'test-smart-import-url');

    verify(
      () => textImport.updateTextAndSource(caption, sourceUrl: _post),
    ).called(1);
    expect(fetches(), 1);
  });

  testWidgets('a copied link is not pasted in as the recipe text', (
    tester,
  ) async {
    await importPost(tester);
    clipboard = _post;

    await tapRow(tester, 'post-paste-text');

    expect(find.byKey(const ValueKey('test-import-box-paste')), findsOneWidget);
    expect(
      tester.widget<SourceUrlDisplay>(find.byType(SourceUrlDisplay)).sourceUrl,
      _post,
    );
    expect(fetches(), 1);
  });

  testWidgets('a saved link is held: listed, and never fetched by itself', (
    tester,
  ) async {
    await importPost(tester);

    await tapRow(tester, 'post-save-link');

    expect(find.text('Länken är sparad'), findsOneWidget);
    expect(find.text('Receptet står inte i inlägget'), findsNothing);
    expect(find.byKey(const ValueKey('import-waiting:$_post')), findsOneWidget);
    expect(find.text('Sparad i dag'), findsOneWidget);
    expect((await WaitingLinksStore().load()).single.held, isTrue);

    connectivity.set(false);
    connectivity.set(true);
    await tester.pumpAndSettle();
    newAppSession();
    await openBox(tester);
    await jobs.last.resume();
    await tester.pumpAndSettle();

    expect(fetches(), 1);
  });

  testWidgets(
    'saving holds the link as given, not the address the import read',
    (
      tester,
    ) async {
      const shared = '$_post?igsh=abc';
      await WaitingLinksStore().add(shared);
      newAppSession();
      await openBox(tester);

      await tapRow(tester, 'post-save-link');
      newAppSession();
      await openBox(tester);
      await jobs.last.resume();
      await tester.pumpAndSettle();

      final row = (await WaitingLinksStore().load()).single;
      expect((row.url, row.held), (shared, true));
      expect(fetches(), 1);
    },
  );

  testWidgets('a waiting link that is not held is fetched on the next open', (
    tester,
  ) async {
    await WaitingLinksStore().add(_post);
    newAppSession();

    await openBox(tester);

    expect(fetches(), 1);
  });

  testWidgets('saving a link that was waiting stops it being fetched again', (
    tester,
  ) async {
    await WaitingLinksStore().add(_post);
    newAppSession();
    await openBox(tester);
    expect(find.text('Receptet står inte i inlägget'), findsOneWidget);

    await tapRow(tester, 'post-save-link');
    newAppSession();
    await openBox(tester);

    expect(fetches(), 1);
  });
}
