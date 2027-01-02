// lib/views/sync/sync_queue_view.dart
//
// P4-U19: "Väntar på synk", the user's view of the offline queue.
//
// The data is schema 3 (P5-U35) through SyncQueueSource.
//
// P6-U08b: a failed change says when it is sent again, and the line counts
// down; a failure offers Spara som kopia and Försök mindre where they apply.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/state_widget.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/offline/sync_queue_source.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/sync/sync_queue_row.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/status_indicators.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

class SyncQueueView extends StatefulWidget {
  const SyncQueueView({this.backTo, this.asSheet = false, super.key});

  /// Drawn as the content of a bottom sheet (see [showSyncQueueSheet]) instead
  /// of a page.
  final bool asSheet;

  /// The name of the view Back returns to, when it is known ("Tillbaka till
  /// Mer", #synkko).
  final String? backTo;

  static const Key syncNowKey = ValueKey<String>('sync-queue-sync-now');
  static const Key emptyKey = ValueKey<String>('sync-queue-empty');
  static const Key unsentKey = ValueKey<String>('sync-queue-unsent');
  static const Key countKey = ValueKey<String>('sync-queue-count');

  @override
  State<SyncQueueView> createState() => _SyncQueueViewState();
}

class _SyncQueueViewState extends State<SyncQueueView> {
  late final SyncQueueSource _source = SyncQueueSource.resolve();
  StreamSubscription<QueueSnapshot>? _subscription;
  StreamSubscription<UnsentWrites>? _unsentSubscription;

  /// Null until the queue has been read once.
  QueueSnapshot? _read;
  QueueSnapshot get _queue => _read ?? QueueSnapshot.empty;

  /// What Firestore's own queue holds (BUT-2854).
  UnsentWrites _unsent = UnsentWrites.unknown;
  bool _unsentFailed = false;
  bool _syncing = false;

  /// The queue could not be read, so an empty list is not "nothing queued".
  bool _loadFailed = false;

  /// Redraws "nästa försök om N s" once a second while a retry time lies
  /// ahead; stopped when none does.
  Timer? _countdown;

  /// The changes an action runs on, by kind and id (never by position).
  final Set<String> _busy = {};

  /// The changes the user chose to throw away, hidden from the list while
  /// their Ångra window is open, by kind and id.
  final Set<String> _discarding = {};

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    _subscription = _source.watchChanges().listen(
      (queue) {
        if (!mounted) return;
        setState(() {
          _read = queue;
          _loadFailed = false;
        });
        _updateCountdown();
      },
      onError: (Object e) {
        AppLogger.warning('SyncQueueView: queue not read: $e');
        if (mounted) setState(() => _loadFailed = true);
      },
    );
    unawaited(_unsentSubscription?.cancel());
    _unsentSubscription = _source.watchUnsentWrites().listen(
      (state) {
        if (!mounted) return;
        setState(() {
          _unsent = state;
          _unsentFailed = false;
        });
      },
      onError: (Object e) {
        AppLogger.warning('SyncQueueView: unsent writes not read: $e');
        if (mounted) setState(() => _unsentFailed = true);
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _unsentSubscription?.cancel();
    _countdown?.cancel();
    super.dispose();
  }

  bool get _retryAhead {
    final now = clock.now();
    return _queue.draining.any((c) => c.nextAttemptAt?.isAfter(now) ?? false);
  }

  void _updateCountdown() {
    if (!_retryAhead) {
      _countdown?.cancel();
      _countdown = null;
      return;
    }
    _countdown ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (!_retryAhead) {
        _countdown?.cancel();
        _countdown = null;
      }
    });
  }

  static String _busyKey(QueuedChange c) => '${c.kind.name}:${c.id}';

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      await _source.syncNow();
    } catch (e) {
      AppLogger.warning('SyncQueueView: sync now failed: $e');
      if (mounted) {
        final l10n = context.l10n;
        SnackBarUtils.showFailure(
          context,
          what: l10n.syncQueueSyncFailed,
          preserved: l10n.syncQueueChangesKept,
          action: FailureAction.retry(_syncNow),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _retry(QueuedChange change) async {
    final key = _busyKey(change);
    if (!_busy.add(key)) return;
    setState(() {});
    try {
      await _source.retry(change);
    } catch (e) {
      AppLogger.warning('SyncQueueView: retry failed: $e');
      if (mounted) {
        final l10n = context.l10n;
        SnackBarUtils.showFailure(
          context,
          what: l10n.syncQueueRetryFailed,
          preserved: l10n.syncQueueChangeKept,
          action: FailureAction.retry(() => _retry(change)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  /// Runs one of a failure's actions, with its failure message. The change
  /// stays under "Väntar på dig" when the action fails.
  Future<void> _act(
    QueuedChange change,
    Future<void> Function(QueuedChange) action, {
    required String Function() failed,
  }) async {
    final key = _busyKey(change);
    if (!_busy.add(key)) return;
    setState(() {});
    try {
      await action(change);
    } catch (e) {
      AppLogger.warning('SyncQueueView: action failed: $e');
      if (mounted) {
        SnackBarUtils.showFailure(
          context,
          what: failed(),
          preserved: context.l10n.syncQueueChangeKept,
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  /// "Spara som kopia". Q6-14 = C: the copy's title
  /// gets "(kopia)", so the user sees which one is the copy.
  void _saveAsCopy(QueuedChange change) {
    final l10n = context.l10n;
    unawaited(
      _act(
        change,
        (c) => _source.saveAsCopy(c, copyTitle: l10n.syncQueueCopyTitle),
        failed: () => context.l10n.syncQueueCopyFailed,
      ),
    );
  }

  /// "Försök mindre" (#synkko).
  void _trySmaller(QueuedChange change) => unawaited(
    _act(
      change,
      _source.trySmaller,
      failed: () => context.l10n.syncQueueTrySmallerFailed,
    ),
  );

  /// "Släng ändringen" is class 1 ("omedelbar + 7 s
  /// Ångra-snackbar"; :140 "Ångra finns där data försvinner"). The change
  /// leaves the list at once and is thrown away only when the Ångra window
  /// closes without Ångra; until then the queue is untouched.
  ///
  /// Q6-11 = B (produktbeslut 2026-09-27b): a new recipe that exists only on
  /// this phone is thrown away only after a confirmation that says so, and
  /// then with the same 7 s Ångra.
  Future<void> _discard(QueuedChange change) async {
    final key = _busyKey(change);
    if (_busy.contains(key) || _discarding.contains(key)) return;
    final l10n = context.l10n;
    if (change.discardAsksFirst) {
      final confirmed =
          await DestructiveConfirmationDialog.show(
            context,
            title: l10n.syncQueueDiscardPhoneOnlyTitle,
            message: '',
            itemName: '',
            customContent: Text(
              l10n.syncQueueDiscardPhoneOnlyBody(
                change.subject ?? l10n.syncQueueUnnamedRecipe,
              ),
              style: AppTextStyles.bodyMedium,
            ),
            primaryActionText: l10n.syncQueueDiscardPhoneOnlyConfirm,
            secondaryActionText: l10n.commonCancel,
          ) ??
          false;
      if (!confirmed || !mounted) return;
    }
    if (_busy.contains(key) || !_discarding.add(key)) return;
    setState(() {});
    final source = _source;
    SnackBarUtils.showUndoDeferred(
      context,
      change.isNeverSyncedRecipe
          ? l10n.syncQueueRecipeDiscarded
          : l10n.syncQueueDiscarded,
      onUndo: () {
        if (mounted) setState(() => _discarding.remove(key));
      },
      onCommit: () async {
        try {
          await source.discard(change);
          // The key stays hidden: the queue's next read no longer has it.
        } catch (e) {
          AppLogger.warning('SyncQueueView: discard failed: $e');
          if (!mounted) return;
          setState(() => _discarding.remove(key));
          final l10n = context.l10n;
          SnackBarUtils.showFailure(
            context,
            what: l10n.syncQueueDiscardFailed,
            preserved: l10n.syncQueueChangeKept,
          );
        }
      },
    );
  }

  /// The queue without the changes whose Ångra window is open.
  QueueSnapshot get _visibleQueue {
    if (_discarding.isEmpty) return _queue;
    return QueueSnapshot(
      [
        ..._queue.needsUser,
        ..._queue.draining,
      ].where((c) => !_discarding.contains(_busyKey(c))),
    );
  }

  /// What stands in place of an empty list. "Allt är sparat" takes an answer
  /// from both queues; until then nothing is claimed.
  Widget _emptyBody(BuildContext context) {
    final l10n = context.l10n;
    if (_loadFailed || _unsentFailed) {
      return StateWidget.error(
        message: l10n.syncQueueLoadFailed,
        actionLabel: l10n.commonRetry,
        onAction: _listen,
      );
    }
    return switch (_read == null ? UnsentWrites.unknown : _unsent) {
      UnsentWrites.unknown => const SizedBox.shrink(),
      UnsentWrites.pending => StateWidget.empty(
        key: SyncQueueView.unsentKey,
        variant: EmptyStateVariant.nothingQueued,
        icon: ButleryIcons.refreshCw,
        title: l10n.syncQueueUnsentTitle,
        subtitle: l10n.syncQueueUnsentBody,
      ),
      UnsentWrites.settled => StateWidget.empty(
        key: SyncQueueView.emptyKey,
        variant: EmptyStateVariant.nothingQueued,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final queue = _visibleQueue;
    final side = ButleryPageBody.margin(context).start;

    // The count as drawn, read as words (#synkko: "7").
    final count = queue.isEmpty
        ? null
        : Semantics(
            label: l10n.offlineBannerPending(queue.total),
            excludeSemantics: true,
            child: Text(
              '${queue.total}',
              key: SyncQueueView.countKey,
              style: AppTextStyles.captionBold.copyWith(
                color: cs.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The offline line as a status: here it has nowhere to lead.
        StatusIndicators.offlineIndicator(),
        Expanded(
          child: queue.isEmpty
              ? _emptyBody(context)
              : ListView(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    side,
                    AppDimensions.space16,
                    side,
                    AppDimensions.space16,
                  ),
                  children: [
                    if (queue.needsUser.isNotEmpty) ...[
                      SectionHeading(
                        l10n.syncQueueNeedsYouHeader(
                          queue.needsUser.length,
                        ),
                        // text.danger, as drawn (#synkko).
                        tone: SectionHeadingTone.attention,
                      ),
                      const SizedBox(height: AppDimensions.space4),
                      Text(
                        l10n.syncQueueNeedsYouHint,
                        style: AppTextStyles.captionBase.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      for (final change in queue.needsUser)
                        SyncQueueNeedsYouCard(
                          key: ValueKey(
                            'sync-card-${change.kind.name}-${change.id}',
                          ),
                          change: change,
                          busy: _busy.contains(_busyKey(change)),
                          onRetry: () => _retry(change),
                          onDiscard: () => unawaited(_discard(change)),
                          onSaveAsCopy: () => _saveAsCopy(change),
                          onTrySmaller: () => _trySmaller(change),
                        ),
                      const SizedBox(height: AppDimensions.space12),
                    ],
                    if (queue.draining.isNotEmpty) ...[
                      ButleryListSection(
                        title: l10n.syncQueueQueuedHeader(
                          queue.draining.length,
                        ),
                        rows: [
                          for (final change in queue.draining)
                            SyncQueueRow(change: change),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.space4),
                      Text(
                        l10n.syncQueueOrderNote,
                        style: AppTextStyles.captionBase.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        if (!queue.isEmpty)
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                side,
                AppDimensions.space12,
                side,
                AppDimensions.space16,
              ),
              child: ActionButtons.outlinedButton(
                context,
                key: SyncQueueView.syncNowKey,
                // Offline the queue cannot be sent; the banner above says
                // why.
                onPressed: _syncing || !_source.isOnline ? null : _syncNow,
                icon: ButleryIcons.refreshCw,
                label: _syncing ? l10n.syncQueueSyncing : l10n.syncQueueSyncNow,
                isExpanded: true,
              ),
            ),
          ),
      ],
    );
    if (!widget.asSheet) {
      return ButleryPage.undersida(
        title: l10n.syncQueueTitle,
        backTo: widget.backTo,
        trailing: count,
        body: body,
      );
    }
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              side,
              AppDimensions.space8,
              side,
              AppDimensions.space8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.syncQueueTitle,
                    style: AppTextStyles.headlineSmall,
                  ),
                ),
                ?count,
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// "Väntar på synk" as a sheet from the bottom, as the offline row on Hem
/// opens it.
Future<void> showSyncQueueSheet(BuildContext context) {
  return showButlerySheet<void>(
    context: context,
    builder: (_) => const SyncQueueView(asSheet: true),
  );
}
