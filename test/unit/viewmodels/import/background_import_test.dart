/// BUT-2484: the link import that goes on while the app is open, and picks up
/// what a closed app left behind.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/pending_import_store.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/linked_recipe_answer.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

class _MockImportManager extends Mock implements ImportManager {}

class _MockStore extends Mock implements PendingImportStore {}

class _FakeConnectivity extends ChangeNotifier
    implements ConnectivityMonitoringService {
  bool online = true;

  @override
  bool get isConnectedToInternet => online;

  void setOnline(bool value) {
    online = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _first = 'https://www.ica.se/recept/pannkakor-1/';
const _second = 'https://www.arla.se/recept/kladdkaka/';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockImportManager manager;
  late _FakeConnectivity connectivity;
  late Recipe recipe;
  late String? Function() ownerBefore;
  final opened = <BackgroundImport>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ownerBefore = AutoSaveManager.defaultOwnerIdProvider;
    AutoSaveManager.defaultOwnerIdProvider = () => 'uid-1';
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    connectivity = _FakeConnectivity();
    TestServiceLocator.registerMock<ConnectivityMonitoringService>(
      connectivity,
    );
    manager = _MockImportManager();
    recipe = RecipeFactory.build(id: 'r1', title: 'Pannkakor');
  });

  tearDown(() async {
    for (final job in opened) {
      job.dispose();
    }
    opened.clear();
    await TestServiceLocator.reset();
    production.ServiceLocator.reset();
    AutoSaveManager.defaultOwnerIdProvider = ownerBefore;
  });

  /// A controller as a new app start would make it, over the same device data.
  BackgroundImport open() {
    final job = BackgroundImport(
      createViewModel: () => SmartImportViewModel(importManager: manager),
    );
    opened.add(job);
    return job;
  }

  /// Every fetch waits for the returned completer of its own.
  List<Completer<ImportManagerResult>> holdFetches() {
    final held = <Completer<ImportManagerResult>>[];
    when(
      () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) {
      final answer = Completer<ImportManagerResult>();
      held.add(answer);
      return answer.future;
    });
    return held;
  }

  List<Object?> fetched() => verify(
    () => manager.autoImport(
      captureAny(),
      onProgress: any(named: 'onProgress'),
    ),
  ).captured;

  void verifyNothingFetched() => verifyNever(
    () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
  );

  Future<PendingImport?> stored() => PendingImportStore().load();

  Future<void> settle() => pumpEventQueue();

  Future<void> startLink(BackgroundImport job, String link) async {
    job.viewModel.updateInput(link);
    unawaited(job.start());
    await settle();
  }

  group('one import', () {
    for (final online in [true, false]) {
      test('a recipe link is answered with its code, and is neither read nor '
          'kept on the device (online: $online)', () async {
        connectivity.online = online;
        final store = _MockStore();
        when(store.clear).thenAnswer((_) async {});
        final job = BackgroundImport(
          store: store,
          createViewModel: () => SmartImportViewModel(importManager: manager),
        );
        opened.add(job);

        await startLink(job, 'butlery.se/r/$linkedRecipeCode');

        expect(
          (job.outcome! as ImportRecipeLink).code,
          linkedRecipeCode,
        );
        verifyZeroInteractions(manager);
        verifyNever(
          () => store.saveRunning(any(), restarts: any(named: 'restarts')),
        );
        expect(await WaitingLinksStore().load(), isEmpty);
      });
    }

    test('a running link is kept on the device, and its recipe stays there '
        'until it is taken, once', () async {
      final held = holdFetches();
      final job = open();
      await startLink(job, _first);

      expect(job.isRunning, isTrue);
      expect(job.outcome, isNull);
      expect(job.take(), isNull);
      expect(((await stored())! as PendingRunning).url, _first);

      held.single.complete(ImportManagerResult.success(recipe));
      await settle();

      expect(job.isRunning, isFalse);
      expect(job.outcome, isA<ImportSucceeded>());
      expect(((await stored())! as PendingReady).recipe.title, 'Pannkakor');

      expect((job.take()! as ImportSucceeded).recipe.title, 'Pannkakor');
      await settle();
      expect(job.take(), isNull);
      expect(job.isOccupied, isFalse);
      expect(await stored(), isNull);
    });

    test('the page the user has open goes along to the import', () async {
      when(
        () => manager.autoImport(
          any(),
          onProgress: any(named: 'onProgress'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => ImportManagerResult.success(recipe));
      final job = open();
      job.viewModel.updateInput(_first);

      await job.start(pageHtml: '<html>lax</html>');

      final sent = verify(
        () => manager.autoImport(
          _first,
          onProgress: any(named: 'onProgress'),
          options: captureAny(named: 'options'),
        ),
      ).captured.single;
      expect(sent, containsPair('pageHtml', '<html>lax</html>'));
    });

    test('a second start while one runs fetches nothing more', () async {
      holdFetches();
      final job = open();
      await startLink(job, _first);

      await job.start();

      expect(fetched(), [_first]);
    });

    test('Avbryt leaves no outcome and nothing on the device, also when the '
        'answer comes afterwards', () async {
      final held = holdFetches();
      final job = open();
      await startLink(job, _first);

      job.cancel();
      held.single.complete(ImportManagerResult.success(recipe));
      await settle();

      expect(job.isOccupied, isFalse);
      expect(job.outcome, isNull);
      expect(await stored(), isNull);
    });

    test('a failed link is not kept for the next app start', () async {
      final held = holdFetches();
      final job = open();
      await startLink(job, _first);

      held.single.complete(ImportManagerResult.failure('nej'));
      await settle();

      expect(job.outcome, isA<ImportFailed>());
      expect(await stored(), isNull);
    });

    test('sign-out while it runs: the late answer tells nobody and writes '
        'nothing back', () async {
      final held = holdFetches();
      final job = BackgroundImport(
        createViewModel: () => SmartImportViewModel(importManager: manager),
      );
      var notified = 0;
      job.addListener(() => notified++);
      await startLink(job, _first);
      final before = notified;

      job.dispose();
      await PendingImportStore.clearAll();
      held.single.complete(ImportManagerResult.success(recipe));
      await settle();

      expect(notified, before);
      expect(await stored(), isNull);
    });
  });

  group('"Läs med AI" (BUT-2808)', () {
    late List<String> consent;
    late FutureOr<bool> Function() save;

    ImportManagerResult marked() => ImportManagerResult.success(
      recipe,
      metadata: const {'aiCouldRead': true},
    );

    BackgroundImport openAsking() {
      consent = [];
      final job = open();
      job.viewModel.grantAiConsentOverride = () async {
        consent.add('yes');
        return save();
      };
      return job;
    }

    setUp(() => save = () => true);

    test(
      'the link stays with the recipe it gave, until the next recipe',
      () async {
        final held = holdFetches();
        final job = openAsking();
        await startLink(job, _first);
        held.single.complete(marked());
        await settle();
        job.take();

        expect(job.linkAiCouldRead('r1'), _first);
        expect(job.linkAiCouldRead('another'), isNull);
        expect(job.linkAiCouldRead(null), isNull);

        await startLink(job, _second);
        held.last.complete(ImportManagerResult.success(recipe));
        await settle();
        expect(job.linkAiCouldRead('r1'), isNull);
      },
    );

    test('nothing is fetched before the yes is saved', () async {
      final held = holdFetches();
      final saved = Completer<bool>();
      save = () => saved.future;
      final job = openAsking();

      final reading = job.readLinkWithAi(_first);
      await settle();
      expect(consent, ['yes']);
      verifyNothingFetched();

      saved.complete(true);
      await settle();
      expect(fetched(), [_first]);
      held.single.complete(ImportManagerResult.success(recipe));
      expect(await reading, AiLinkRead.finished);
      expect(consent, hasLength(1));
    });

    test('a yes that could not be saved fetches nothing', () async {
      save = () => false;
      final job = openAsking();

      expect(await job.readLinkWithAi(_first), AiLinkRead.consentNotSaved);

      save = () => throw Exception('nere');
      expect(await job.readLinkWithAi(_first), AiLinkRead.consentNotSaved);
      verifyNothingFetched();
    });

    test('an import that runs, or is done and not shown, is in the way and '
        'left alone', () async {
      final held = holdFetches();
      final job = openAsking();
      await startLink(job, _first);
      expect(job.aiReadBlock, AiLinkRead.busy);
      expect(await job.readLinkWithAi(_second), AiLinkRead.busy);

      held.single.complete(marked());
      await settle();
      expect(job.isRunning, isFalse);
      expect(job.aiReadBlock, AiLinkRead.busy);
      expect(await job.readLinkWithAi(_second), AiLinkRead.busy);

      expect((job.take()! as ImportSucceeded).recipe.title, 'Pannkakor');
      expect(job.aiReadBlock, isNull);
      expect(fetched(), [_first]);
      expect(consent, isEmpty);
    });

    test('offline nothing is saved, fetched or put in Väntar', () async {
      connectivity.online = false;
      final job = openAsking();

      expect(await job.readLinkWithAi(_first), AiLinkRead.offline);

      expect(consent, isEmpty);
      verifyNothingFetched();
      expect(await WaitingLinksStore().load(), isEmpty);
    });

    test('what changed while the yes was saved counts', () async {
      holdFetches();
      final job = openAsking();
      save = () {
        connectivity.online = false;
        return true;
      };
      expect(await job.readLinkWithAi(_first), AiLinkRead.offline);

      connectivity.online = true;
      save = () => true;
      await job.readLinkWithAi(_first, stillWanted: () => false);
      verifyNothingFetched();

      save = () async {
        await startLink(job, _second);
        return true;
      };
      expect(await job.readLinkWithAi(_first), AiLinkRead.busy);
      expect(fetched(), [_second]);
    });
  });

  group('after the app was closed', () {
    test('a link that was running is fetched again, at most twice', () async {
      holdFetches();
      await PendingImportStore().saveRunning(_first);

      // Each new controller is the app started again, the fetch never ending.
      for (final restart in [1, 2]) {
        unawaited(open().resume());
        await settle();
        expect(fetched(), [_first], reason: 'restart $restart');
        expect(((await stored())! as PendingRunning).restarts, restart);
      }

      unawaited(open().resume());
      await settle();

      verifyNothingFetched();
      expect(await stored(), isNull);
    });

    test('a read recipe comes back without being fetched', () async {
      await PendingImportStore().saveReady(recipe, const ['Sylt']);
      final job = open();

      await job.resume();

      final outcome = job.outcome! as ImportSucceeded;
      expect(outcome.recipe.title, 'Pannkakor');
      expect(outcome.relatedNames, ['Sylt']);
      verifyNothingFetched();
    });

    test('the catch-up happens once per session', () async {
      await PendingImportStore().saveReady(recipe, const []);
      final job = open();
      await job.resume();
      job.take();
      await settle();
      await PendingImportStore().saveReady(recipe, const []);

      await job.resume();

      expect(job.outcome, isNull);
    });

    test('signed out during the catch-up, nothing is fetched', () async {
      await PendingImportStore().saveRunning(_first);
      final job = BackgroundImport(
        createViewModel: () => SmartImportViewModel(importManager: manager),
      );

      final catchUp = job.resume();
      job.dispose();
      await catchUp;

      verifyNothingFetched();
    });

    test('started again with no network, the link waits and is fetched when '
        'the network is back', () async {
      holdFetches();
      await PendingImportStore().saveRunning(_first);
      connectivity.online = false;
      final job = open();
      await job.resume();
      await settle();
      expect((await WaitingLinksStore().load()).map((l) => l.url), [_first]);

      connectivity.setOnline(true);
      await settle();

      expect(fetched(), [_first]);
    });
  });

  test('a box\'s own import leaves what the shared one saved alone', () async {
    final held = holdFetches();
    await PendingImportStore().saveRunning(_second);
    final job = BackgroundImport(
      persists: false,
      createViewModel: () => SmartImportViewModel(importManager: manager),
    );
    opened.add(job);

    await startLink(job, _first);
    expect(((await stored())! as PendingRunning).url, _second);

    held.single.complete(ImportManagerResult.success(recipe));
    await settle();
    expect(((await stored())! as PendingRunning).url, _second);

    job.take();
    job.cancel();
    await settle();
    expect(((await stored())! as PendingRunning).url, _second);
  });

  group('waiting links', () {
    test('the oldest is fetched when nothing else is going on', () async {
      holdFetches();
      await WaitingLinksStore().add(_first);
      await WaitingLinksStore().add(_second);
      final job = open();

      unawaited(job.resume());
      await settle();
      await job.fetchWaiting();

      expect(fetched(), [_first]);
    });

    test(
      'Avbryt goes on to the next waiting link, not the one it stopped',
      () async {
        holdFetches();
        await WaitingLinksStore().add(_first);
        await WaitingLinksStore().add(_second);
        final job = open();
        await startLink(job, _first);

        job.cancel();
        await settle();

        expect(fetched(), [_first, _second]);
      },
    );

    test('a link given up on is not fetched from Väntar either', () async {
      holdFetches();
      await PendingImportStore().saveRunning(
        _first,
        restarts: BackgroundImport.maxRestarts,
      );
      await WaitingLinksStore().add(_first);
      await WaitingLinksStore().add(_second);

      unawaited(open().resume());
      await settle();

      expect(fetched(), [_second]);
    });

    test('none is fetched over typed text, or before the recipe waiting for '
        'review is taken', () async {
      holdFetches();
      await WaitingLinksStore().add(_second);
      final job = open()..fieldInUse = true;

      await job.fetchWaiting();
      verifyNothingFetched();

      job.fieldInUse = false;
      await PendingImportStore().saveReady(recipe, const []);
      await job.resume();
      await job.fetchWaiting();
      verifyNothingFetched();

      job.take();
      unawaited(job.fetchWaiting());
      await settle();
      expect(fetched(), [_second]);
    });
  });
}
