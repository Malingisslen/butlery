import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/services/import/pending_import_store.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/viewmodels/import/waiting_list.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';

/// How a press on "Läs med AI" went. [finished] says nothing of what the
/// reading gave: that is in [BackgroundImport.outcome], null after Avbryt.
enum AiLinkRead { finished, busy, offline, consentNotSaved }

/// The link import, kept alive while the app is open so it goes on when the
/// user leaves the import box (BUT-2484).
///
/// It owns the box's [SmartImportViewModel] and is registered in the user scope,
/// so every sign-out disposes it, which stops the import. What an import gave stays in
/// [outcome] until the box takes it with [take].
class BackgroundImport extends ChangeNotifier {
  BackgroundImport({
    required SmartImportViewModel Function() createViewModel,
    PendingImportStore? store,
    WaitingLinksStore? waitingLinks,
    this.persists = true,
  }) : _create = createViewModel,
       _store = store ?? PendingImportStore(),
       _waitingLinks = waitingLinks;

  /// How many app starts may fetch an interrupted link again, so a link that
  /// takes the app down cannot cost an import every time.
  static const int maxRestarts = 2;

  /// False for a box's own import, which must not overwrite the shared one's
  /// saved state.
  final bool persists;

  final SmartImportViewModel Function() _create;
  final PendingImportStore _store;
  final WaitingLinksStore? _waitingLinks;

  SmartImportViewModel? _viewModel;
  WaitingList? _waiting;
  SmartImportResult? _outcome;
  String _link = '';

  /// The last recipe AI could have read, and the link it came from. In memory
  /// only, for the review that opens next.
  ({String recipeId, String link})? _aiCouldRead;
  bool _wasOnline = true;
  bool _resumed = false;
  bool _disposed = false;

  /// The box holds typed text, which a waiting link must not replace.
  bool fieldInUse = false;

  SmartImportViewModel get viewModel {
    final existing = _viewModel;
    if (existing != null) return existing;
    final created = _create()..addListener(_onViewModel);
    _wasOnline = created.isOnline;
    return _viewModel = created;
  }

  WaitingList get _list => _waiting ??= WaitingList(store: _waitingLinks);

  bool get isRunning => _viewModel?.isImporting ?? false;

  /// What the last import gave, until the box has shown it.
  SmartImportResult? get outcome => isRunning ? null : _outcome;

  bool get isOccupied => isRunning || _outcome != null;

  /// The link being fetched, or the one [outcome] came from.
  String get link => _link;

  /// Imports what the view model holds. [pageHtml] is the link's page when the
  /// user already has it open.
  Future<void> start({String? pageHtml}) =>
      _run((vm) => vm.startImport(pageHtml: pageHtml));

  /// Carries on after the AI question, which is asked in the box.
  Future<void> readWithAi() => _run((vm) => vm.readWithAi());

  Future<void> goOnWithoutAi() => _run((vm) => vm.goOnWithoutAi());

  /// The link [recipeId] was imported from, when AI could have read its page
  /// and the user has not said yes to AI.
  String? linkAiCouldRead(String? recipeId) =>
      recipeId != null && recipeId == _aiCouldRead?.recipeId
      ? _aiCouldRead?.link
      : null;

  /// Why [readLinkWithAi] would not start now, or null. An import that is done
  /// but not shown yet is in the way too: a new one would replace it.
  AiLinkRead? get aiReadBlock => isOccupied
      ? AiLinkRead.busy
      : viewModel.isOnline
      ? null
      : AiLinkRead.offline;

  /// Reads [link] again after a yes the user gave just now. The yes is saved
  /// first, and nothing is fetched or sent when it was not.
  /// [stillWanted] is asked once the yes is saved.
  Future<AiLinkRead> readLinkWithAi(
    String link, {
    bool Function()? stillWanted,
  }) async {
    final block = aiReadBlock;
    if (block != null) return block;
    if (!await viewModel.saveAiYes()) return AiLinkRead.consentNotSaved;
    if (_disposed || !(stillWanted?.call() ?? true)) return AiLinkRead.finished;
    // A waiting link may have started meanwhile.
    final blockNow = aiReadBlock;
    if (blockNow != null) return blockNow;
    viewModel.updateInput(link);
    await _run((vm) => vm.startImport(askedForAi: true));
    return AiLinkRead.finished;
  }

  /// "Utan AI" after the AI limit, asked in the box.
  Future<void> retryWithoutLlm() => _run((vm) => vm.retryWithoutLlm());

  Future<void> _run(
    Future<SmartImportResult> Function(SmartImportViewModel) ask, {
    int restarts = 0,
  }) async {
    final vm = viewModel;
    if (vm.isImporting) return;
    _outcome = null;
    _link = vm.input.trim();
    final isLink = vm.detection?.isUrl == true;
    // A recipe link is not fetched, and is never written on the device.
    if (isLink && persists && recipeLinkCodeOfShared(_link) == null) {
      unawaited(_store.saveRunning(_link, restarts: restarts));
    }

    final result = await ask(vm);
    if (_disposed) return;

    // Avbryt answers an empty failure.
    if (result is ImportFailed && result.message.isEmpty) return;
    _outcome = result;
    if (result is ImportSucceeded) {
      final id = result.recipe.id;
      _aiCouldRead = vm.aiCouldRead && id.isNotEmpty
          ? (recipeId: id, link: _link)
          : null;
    }
    if (persists) {
      if (result is ImportSucceeded) {
        await _store.saveReady(result.recipe, result.relatedNames);
      } else {
        await _store.clear();
      }
    }
    if (!_disposed) notifyListeners();
  }

  void cancel() {
    _viewModel?.cancelImport();
    _outcome = null;
    if (persists) unawaited(_store.clear());
    _list.skip(_link);
    notifyListeners();
    unawaited(fetchWaiting());
  }

  /// Hands [outcome] to the box, which shows it now.
  SmartImportResult? take() {
    if (isRunning) return null;
    final taken = _outcome;
    if (taken == null) return null;
    _outcome = null;
    if (persists) unawaited(_store.clear());
    notifyListeners();
    return taken;
  }

  /// Picks up what was left when the app closed, then the waiting links. Does
  /// its work once per signed-in session.
  Future<void> resume() async {
    if (_resumed) return;
    _resumed = true;
    // Reading the list drops another account's links, offline too.
    await _list.reload();
    final pending = await _store.load();
    if (_disposed || isOccupied) return;
    switch (pending) {
      case PendingReady(:final recipe, :final relatedNames):
        _link = recipe.sourceUrl.orEmpty();
        _outcome = ImportSucceeded(recipe, relatedNames: relatedNames);
        notifyListeners();
        return;
      case PendingRunning(:final url, :final restarts)
          when restarts < maxRestarts:
        viewModel.updateInput(url);
        await _run((vm) => vm.startImport(), restarts: restarts + 1);
        // Saved for later asks for no answer, and holding it would keep the
        // waiting link from being fetched when the network is back.
        if (!_disposed && _outcome is ImportSavedForLater) take();
        return;
      case PendingRunning(:final url):
        // Given up on, so not once more from the waiting list either.
        _list.skip(url);
        await _store.clear();
      case null:
        break;
    }
    await fetchWaiting();
  }

  /// Starts the oldest waiting link when nothing else is going on.
  Future<void> fetchWaiting() async {
    bool idle() =>
        !_disposed && !isOccupied && !fieldInUse && viewModel.isOnline;
    if (!idle()) return;
    final next = await _list.next();
    if (next == null || !idle()) return;
    viewModel.updateInput(next);
    await start();
  }

  void _onViewModel() {
    final online = _viewModel?.isOnline ?? true;
    final back = online && !_wasOnline;
    _wasOnline = online;
    notifyListeners();
    if (back) unawaited(fetchWaiting());
  }

  @override
  void dispose() {
    _disposed = true;
    _viewModel?.removeListener(_onViewModel);
    _viewModel?.cancelImport();
    _viewModel?.dispose();
    _waiting?.dispose();
    super.dispose();
  }
}
