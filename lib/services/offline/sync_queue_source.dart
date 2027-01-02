// lib/services/offline/sync_queue_source.dart
//
// P4-U19: what the "Väntar på synk" view and the top-bar queue indicator
// read. "Mer → Väntar på synk: antal poster, vad de rör, ålder, och de
// permanenta felen först. Nås även från köindikatorn i toppfältet."
// The queue itself is schema 3 (P5-U35): both queues,
// one count (AppDatabase.watchQueueCounts).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/core/storage/drift/queue_counts.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/messaging_repository.dart';
import 'package:butlery/services/offline/queued_change.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/services/offline/unsent_writes.dart';
import 'package:butlery/services/offline/sync_queue_reader.dart'
    if (dart.library.html) 'package:butlery/services/offline/sync_queue_reader_web.dart';

export 'package:butlery/core/storage/drift/queue_counts.dart';
export 'package:butlery/services/offline/queued_change.dart';
export 'package:butlery/services/offline/unsent_writes.dart' show UnsentWrites;

/// Reads and acts on the signed-in user's offline queue.
abstract class SyncQueueSource {
  const SyncQueueSource();

  /// Replaces the source every widget resolves, for tests.
  @visibleForTesting
  static SyncQueueSource? debugOverride;

  /// Set by the app's DI wiring when a user signs in. Until then the queue
  /// reads as empty.
  static SyncQueueSource appSource = const OfflineSyncQueueSource.unwired();

  /// The source the app uses: the offline database of the signed-in user.
  static SyncQueueSource resolve() => debugOverride ?? appSource;

  /// The counts, live. Both queues, one number (AppDatabase.watchQueueCounts).
  Stream<QueueCounts> watchCounts();

  /// Every waiting change, live.
  Stream<QueueSnapshot> watchChanges();

  /// Whether writes wait in Firestore's own queue, live: the shopping list,
  /// the pantry and the weekly menu are saved there and never show in
  /// [watchChanges]. A state that cannot be read is an error, never
  /// [UnsentWrites.settled].
  Stream<UnsentWrites> watchUnsentWrites();

  /// Whether the device is online right now.
  bool get isOnline;

  /// Whether the queue has emptied and the device is online, live: true
  /// when nothing is left for the queue to send by itself. Permanent
  /// failures do not count, since they never leave without the user.
  /// Conflict notices wait for this ("Konfliktbannern
  /// visas när kön töms, inte medan appen är offline").
  Stream<bool> watchSettled() =>
      watchCounts().map((c) => c.draining == 0 && isOnline).distinct();

  /// Sends the queue now. Resolves when the attempt is over.
  Future<void> syncNow();

  /// "Försök igen" on a permanent failure: it goes back into the queue.
  Future<void> retry(QueuedChange change);

  /// "Släng ändringen": only ever called after the user chose it and let the
  /// 7 s Ångra window close.
  Future<void> discard(QueuedChange change);

  /// "Spara som kopia": the recipe's content on the
  /// device becomes a new recipe of the user's own, queued to be saved, and
  /// the failure leaves the queue. Only for [QueuedChange.canSaveAsCopy].
  /// The copy's title is [copyTitle] of the original's (Q6-14 = C).
  Future<void> saveAsCopy(
    QueuedChange change, {
    required String Function(String title) copyTitle,
  });

  /// "Försök mindre": a too-large image is sent
  /// again as a smaller copy. Only for [QueuedChange.canTrySmaller].
  Future<void> trySmaller(QueuedChange change);
}

/// The signed-in user's queue in the offline database. Everything fails
/// closed to "nothing waits" when the offline store is not ready or nobody is
/// signed in, so the indicator and the view never invent a number.
///
/// The user is the one the auth repository has signed in, the same source
/// the sync manager sends the queue for (OfflineSyncManager reads
/// `AuthRepository.currentUserId`).
class OfflineSyncQueueSource extends SyncQueueSource {
  const OfflineSyncQueueSource({
    required this.offlineService,
    required this.authRepository,
    required this.messaging,
    this.photoCopier = _none,
    this.unsentWrites,
  });

  /// Nothing is wired: every read says nothing waits.
  const OfflineSyncQueueSource.unwired()
    : offlineService = _none,
      authRepository = _none,
      messaging = _noMessaging,
      photoCopier = _none,
      unsentWrites = null;

  static Null _none() => null;

  static MessagingRepository _noMessaging() =>
      throw StateError('No messaging repository is wired');

  /// Null while the offline store is not registered.
  final OfflineService? Function() offlineService;

  /// Who is signed in. Null while auth is not registered.
  final AuthRepository? Function() authRepository;

  final MessagingRepository Function() messaging;

  final RecipePhotoCopier? Function() photoCopier;

  /// Null while nothing is wired.
  final UnsentWritesProbe? unsentWrites;

  ({OfflineService offline, String userId})? _signedIn() {
    try {
      final service = offlineService();
      if (service == null || !service.isInitialized) return null;
      final userId = authRepository()?.currentUserId;
      if (userId == null || userId.isEmpty) return null;
      return (offline: service, userId: userId);
    } catch (e) {
      AppLogger.warning('SyncQueueSource: offline service unavailable: $e');
      return null;
    }
  }

  @override
  Stream<QueueCounts> watchCounts() {
    final signedIn = _signedIn();
    if (signedIn == null) return Stream.value(QueueCounts.empty);
    try {
      return signedIn.offline.database.watchQueueCounts(signedIn.userId);
    } catch (e) {
      AppLogger.warning('SyncQueueSource: counts unavailable: $e');
      return Stream.value(QueueCounts.empty);
    }
  }

  @override
  Stream<QueueSnapshot> watchChanges() {
    final signedIn = _signedIn();
    if (signedIn == null) return Stream.value(QueueSnapshot.empty);
    try {
      return watchQueuedChanges(
        signedIn.offline.database,
        signedIn.userId,
      ).map(QueueSnapshot.new);
    } catch (e) {
      AppLogger.warning('SyncQueueSource: queue unavailable: $e');
      return Stream.value(QueueSnapshot.empty);
    }
  }

  /// Needs no offline store, so it also answers where that is missing (the
  /// web) or not open yet.
  @override
  Stream<UnsentWrites> watchUnsentWrites() {
    try {
      final auth = authRepository();
      final probe = unsentWrites;
      if (auth == null || probe == null) {
        return Stream.error(StateError('Unsent writes are not wired'));
      }
      if (auth.currentUserId?.isEmpty ?? true) {
        return Stream.value(UnsentWrites.settled);
      }
      return probe.watch(
        connectivity: offlineService(),
        // The first count is what was already there when the view opened.
        queueChanges: watchCounts().skip(1),
      );
    } catch (e, stack) {
      return Stream.error(e, stack);
    }
  }

  @override
  bool get isOnline => _signedIn()?.offline.isOnline ?? true;

  /// As [SyncQueueSource.watchSettled], and also re-read when the device
  /// goes on- or offline (OfflineService notifies on connectivity changes),
  /// so an empty queue is released on reconnect.
  @override
  Stream<bool> watchSettled() {
    final signedIn = _signedIn();
    if (signedIn == null) return Stream.value(true);
    final offline = signedIn.offline;
    StreamSubscription<QueueCounts>? counts;
    int? draining;
    late final StreamController<bool> controller;
    void emit() {
      final n = draining;
      if (n != null && !controller.isClosed) {
        controller.add(n == 0 && offline.isOnline);
      }
    }

    controller = StreamController<bool>(
      onListen: () {
        offline.addListener(emit);
        counts = watchCounts().listen(
          (c) {
            draining = c.draining;
            emit();
          },
          onError: controller.addError,
          onDone: controller.close,
        );
      },
      onCancel: () async {
        offline.removeListener(emit);
        await counts?.cancel();
      },
    );
    return controller.stream.distinct();
  }

  @override
  Future<void> syncNow() async {
    final signedIn = _signedIn();
    if (signedIn == null) return;
    await signedIn.offline.syncNow();
  }

  @override
  Future<void> retry(QueuedChange change) async {
    final signedIn = _signedIn();
    if (signedIn == null) return;
    final offline = signedIn.offline;
    await retryQueuedChange(
      offline.database,
      change,
      userId: signedIn.userId,
    );
    await offline.refreshSyncState();
    if (offline.isOnline) unawaited(offline.syncNow());
  }

  @override
  Future<void> saveAsCopy(
    QueuedChange change, {
    required String Function(String title) copyTitle,
  }) async {
    final signedIn = _signedIn();
    if (signedIn == null) return;
    final offline = signedIn.offline;
    final copier = photoCopier();
    final original = copier == null
        ? null
        : await readQueuedRecipe(offline.database, signedIn.userId, change);
    // BUT-2618: the original's photos go with the original.
    final photos = original == null
        ? RecipePhotoCopies.none
        : await copier!.copyFor(
            original,
            userId: signedIn.userId,
            others: [original],
          );
    // The copy can take long enough for another account to sign in. The copied
    // files stay: only their owner may delete them.
    if (_signedIn()?.userId != signedIn.userId) {
      throw StateError('The signed-in user changed during the save');
    }
    try {
      await saveQueuedChangeAsCopy(
        offline.database,
        signedIn.userId,
        change,
        copyTitle: copyTitle,
        withOwnPhotos: photos.applyTo,
      );
    } catch (_) {
      await copier?.discard(photos);
      rethrow;
    }
    await offline.refreshSyncState();
    if (offline.isOnline) unawaited(offline.syncNow());
  }

  @override
  Future<void> trySmaller(QueuedChange change) async {
    final signedIn = _signedIn();
    if (signedIn == null) return;
    final offline = signedIn.offline;
    await retrySmallerQueuedChange(offline.database, signedIn.userId, change);
    await offline.refreshSyncState();
    if (offline.isOnline) unawaited(offline.syncNow());
  }

  @override
  Future<void> discard(QueuedChange change) async {
    final signedIn = _signedIn();
    if (signedIn == null) return;
    final recipeId = await discardQueuedChange(
      signedIn.offline.database,
      signedIn.userId,
      change,
    );
    await signedIn.offline.refreshSyncState();
    if (change.isChatImage) await _takeDownChatMessage(change.entityId!);
    if (recipeId == null) return;
    // A never-synced recipe went with its create (discardQueuedChange).
    if (change.isNeverSyncedRecipe) {
      signedIn.offline.announceRecipeDropped(recipeId);
    } else {
      signedIn.offline.announceRecipeLeftQueue(recipeId);
    }
  }

  /// The message of a thrown-away chat image would otherwise stay as an empty
  /// "Bild på väg" for the others. Firestore keeps the delete if the device is
  /// offline, so it reaches the server after the message it removes.
  Future<void> _takeDownChatMessage(String messageId) async {
    try {
      await messaging().deleteMessage(messageId);
    } catch (e) {
      AppLogger.warning('SyncQueueSource: chat message not taken down: $e');
    }
  }
}
