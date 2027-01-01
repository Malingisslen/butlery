import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/content_time_labels.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/recipe_suggester.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/services/social/modules/recipe_share_request_module.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/views/realtime/recipe_suggestion_view.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/guest/guest_account_sheet.dart';
import 'package:butlery/widgets/guest/guest_gate.dart';
import 'package:butlery/widgets/realtime/conflict_opener.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_count.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_sheet.dart';

/// Feeds [RecipeWaitingRow] and its sheet: a version conflict on the recipe
/// and, for the recipe's owner, the pending suggestions, the open share request
/// and the comments written since the owner last had the comments open.
class RecipeWaitingRowHost extends StatefulWidget {
  const RecipeWaitingRowHost({
    super.key,
    required this.recipeId,
    required this.commentsKey,
    this.isOwner = true,
    this.watchSuggestions = true,
    this.shareRequest,
  });

  final String recipeId;

  /// Where the comments section sits, scrolled to from the sheet.
  final GlobalKey commentsKey;

  /// Suggestions, the share request and comments wait for the owner only; a
  /// member who is not the owner can still have a conflict to open.
  final bool isOwner;
  final bool watchSuggestions;

  /// The share request the owner arrived through, while it is unanswered.
  final SocialRequest? shareRequest;

  @override
  State<RecipeWaitingRowHost> createState() => _RecipeWaitingRowHostState();
}

class _RecipeWaitingRowHostState extends State<RecipeWaitingRowHost> {
  static const _store = RecipeCommentSeenStore();

  StreamSubscription<List<RecipeSuggestion>>? _sub;
  StreamSubscription<ConflictEvent>? _conflictSub;
  StreamSubscription<List<RecipeSuggestion>>? _mineSub;
  List<RecipeSuggestion> _suggestions = const [];
  List<RecipeSuggestion> _mine = const [];
  ConflictEvent? _conflict;
  bool _shareOpen = true;
  DateTime? _lastSeen;
  String? _uid;

  // Rebuilds an open sheet when the state behind it changes.
  final _changes = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _uid = ServiceLocator.get<PermissionService>().currentUserId;
    _listenToConflicts();
    if (!widget.watchSuggestions) return;
    if (!widget.isOwner) {
      _listenToOwnSuggestions();
      return;
    }
    _sub = ServiceLocator.tryGet<RecipeSuggestionService>()
        ?.watchPendingToMe(widget.recipeId)
        .listen(
          (rows) {
            if (!mounted) return;
            setState(() => _suggestions = rows);
            _changes.value++;
            _findSuggesters(rows);
          },
          onError: (Object e) =>
              AppLogger.error('Could not read suggestions', e),
        );
    RecipeCommentSeenStore.changes.addListener(_loadLastSeen);
    unawaited(_firstVisit());
  }

  @override
  void dispose() {
    RecipeCommentSeenStore.changes.removeListener(_loadLastSeen);
    unawaited(_sub?.cancel());
    unawaited(_conflictSub?.cancel());
    unawaited(_mineSub?.cancel());
    _changes.dispose();
    super.dispose();
  }

  /// Suggesters who are not friends, by uid (BUT-2660).
  final Map<String, RecipeSuggester> _strangers = {};

  void _findSuggesters(List<RecipeSuggestion> rows) {
    if (!recipeInvitationsOn()) return;
    final friends = ServiceLocator.tryGet<FriendsReader>();
    for (final uid in {for (final s in rows) s.suggesterId}) {
      if (friends?.friendByUid(uid) != null || _strangers.containsKey(uid)) {
        continue;
      }
      unawaited(
        findRecipeSuggester(
          uid,
          friends: friends,
          profiles: ServiceLocator.tryGet<ProfileDirectory>(),
        ).then((found) => _changed(() => _strangers[uid] = found)),
      );
    }
  }

  String _suggesterName(RecipeSuggestion s) {
    final name = RecipeSuggestionService.suggesterNameOf(
      s,
      ServiceLocator.tryGet<FriendsReader>(),
    );
    return name.isEmpty ? (_strangers[s.suggesterId]?.name).orEmpty() : name;
  }

  void _listenToConflicts() {
    final svc = ServiceLocator.tryGet<RealtimeSyncService>();
    if (svc == null) return;
    // BUT-2213: a queue notice released while this recipe was not on screen
    // waits in the service until the user chooses or closes it.
    _conflict = svc.pendingQueuedConflict(widget.recipeId);
    _conflictSub = svc.conflictStream.listen((event) {
      if (!mounted || event.docId != widget.recipeId) return;
      setState(() => _conflict = event);
      _changes.value++;
    });
  }

  // Someone who is not the owner sees what became of their own suggestion.
  void _listenToOwnSuggestions() {
    _mineSub = ServiceLocator.tryGet<RecipeSuggestionService>()
        ?.watchMine(widget.recipeId)
        .listen(
          (rows) {
            if (!mounted) return;
            setState(() => _mine = rows);
            _changes.value++;
          },
          onError: (Object e) =>
              AppLogger.error('Could not read your suggestions', e),
        );
  }

  // A suggestion kept from a conflict already has its own "Se ditt förslag"
  // row, so it is not listed twice.
  RecipeSuggestion? get _newestMine =>
      _conflict?.entity == ConflictEntity.recipeShared
      ? null
      : RecipeSuggestionService.stillKept(_mine).firstOrNull;

  void _changed(VoidCallback update) {
    if (!mounted) return;
    setState(update);
    _changes.value++;
  }

  Future<void> _firstVisit() async {
    final uid = _uid;
    if (uid == null) return;
    final seen = await _store.lastSeen(uid, widget.recipeId);
    if (seen == null) {
      await _store.markSeen(uid, widget.recipeId, clock.now());
    } else if (mounted) {
      setState(() => _lastSeen = seen);
    }
  }

  Future<void> _loadLastSeen() async {
    final uid = _uid;
    if (uid == null) return;
    final seen = await _store.lastSeen(uid, widget.recipeId);
    if (mounted) _changed(() => _lastSeen = seen);
  }

  bool get _sharePending =>
      widget.isOwner && _shareOpen && widget.shareRequest != null;

  int _unreadComments(SocialRecipeViewModel? social) {
    if (social == null) return 0;
    return RecipeWaitingCount.unreadComments(
      social.topLevelComments
          .where((c) => c.recipeId == widget.recipeId)
          .toList(),
      ownUserId: _uid,
      lastSeen: _lastSeen,
    );
  }

  List<RecipeSuggestion> get _kept => widget.isOwner
      ? RecipeSuggestionService.stillKept(_suggestions)
      : const [];

  List<RecipeWaitingPerson> _people() {
    final friends = ServiceLocator.tryGet<FriendsReader>()?.friendsList;
    final people = <RecipeWaitingPerson>[];
    final seen = <String>{};
    for (final s in _kept) {
      if (!seen.add(s.suggesterId)) continue;
      final friend = friends?.where((f) => f.uid == s.suggesterId).firstOrNull;
      people.add(
        RecipeWaitingPerson(
          name: _suggesterName(s),
          imageUrl: friend?.avatarUrl ?? _strangers[s.suggesterId]?.avatarUrl,
        ),
      );
    }
    final request = _sharePending ? widget.shareRequest : null;
    if (request != null) {
      people.add(RecipeWaitingPerson(name: request.fromUserName.orEmpty()));
    }
    return people;
  }

  Future<void> _openSheet() async {
    if (_soleSuggestion case final only?) {
      await RecipeSuggestionView.show(context, only, asOwner: widget.isOwner);
      _changed(() {});
      return;
    }
    final social = widget.isOwner
        ? context.read<SocialRecipeViewModel>()
        : null;
    await showButlerySheet<void>(
      context: context,
      builder: (sheetContext) => ValueListenableBuilder<int>(
        valueListenable: _changes,
        builder: (_, _, _) {
          final items = _items(sheetContext.l10n, social, sheetContext);
          if (items.isEmpty) {
            // Everything was dealt with while the sheet was open.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!sheetContext.mounted) return;
              // A page pushed over the sheet must not be the one popped.
              if (ModalRoute.of(sheetContext)?.isCurrent != true) return;
              Navigator.of(sheetContext).maybePop();
            });
          }
          return RecipeWaitingSheet(items: items);
        },
      ),
    );
  }

  /// The suggestion to open at once when nothing else waits (BUT-2660).
  RecipeSuggestion? get _soleSuggestion {
    if (!recipeInvitationsOn() || _conflict != null || _sharePending) {
      return null;
    }
    final social = widget.isOwner
        ? context.read<SocialRecipeViewModel>()
        : null;
    // A decided suggestion of one's own opens the list, whose row says what
    // became of it.
    final mine = _newestMine;
    final suggestions = widget.isOwner
        ? _kept
        : [if (mine != null && mine.isPending) mine];
    if (suggestions.length != 1 || _unreadComments(social) > 0) return null;
    return suggestions.single;
  }

  List<RecipeWaitingItem> _items(
    AppLocalizations l,
    SocialRecipeViewModel? social,
    BuildContext sheetContext,
  ) {
    final conflict = _conflict;
    final unread = _unreadComments(social);
    final mine = _newestMine;
    final request = _sharePending ? widget.shareRequest : null;
    return [
      if (conflict != null)
        RecipeWaitingItem(
          key: 'recipeWaiting.conflict',
          text: _conflictText(l, conflict),
          actionLabel: conflict.entity == ConflictEntity.recipeShared
              ? l.recipeSuggestionSeeMine
              : l.recipeWaitingSee,
          onAction: () => ConflictOpener.open(
            context,
            conflict,
            onResolved: () => _changed(() => _conflict = null),
          ),
          // Closing the notice also lets go of the one the service holds, so
          // it does not come back when the recipe is opened again.
          onDismiss: () {
            ServiceLocator.tryGet<RealtimeSyncService>()?.clearQueuedConflict(
              widget.recipeId,
            );
            _changed(() => _conflict = null);
          },
        ),
      if (mine != null)
        RecipeWaitingItem(
          key: 'recipeWaiting.mine.${mine.id}',
          text: _mineText(l, mine),
          actionLabel: l.recipeSuggestionSeeMine,
          onAction: () => unawaited(
            Future<void>.sync(
              () => RecipeSuggestionView.show(context, mine, asOwner: false),
            ).whenComplete(() => _changed(() {})),
          ),
        ),
      for (final s in _kept)
        () {
          final name = _suggesterName(s);
          return RecipeWaitingItem(
            key: 'recipeWaiting.suggestion.${s.id}',
            text: name.isEmpty
                ? l.recipeWaitingSuggestionUnnamed
                : l.recipeWaitingSuggestion(name),
            actionLabel: l.recipeWaitingSee,
            // The sheet may have emptied under the page; rebuild it on return.
            onAction: () => unawaited(
              Future<void>.sync(
                () => RecipeSuggestionView.show(context, s, asOwner: true),
              ).whenComplete(() => _changed(() {})),
            ),
          );
        }(),
      if (request != null)
        () {
          final name = request.fromUserName.orEmpty();
          return RecipeWaitingItem(
            key: 'recipeWaiting.share',
            text: l.recipeShareRequestBanner(name),
            actionLabel: l.recipeShareRequestShareAction(name),
            // The sheet's scrim would cover the snackbar that confirms or
            // offers "Försök igen", so the sheet closes first.
            onAction: () {
              Navigator.of(sheetContext).maybePop();
              unawaited(_onShare(request, name));
            },
            onDismiss: () => _changed(() => _shareOpen = false),
          );
        }(),
      if (unread > 0)
        RecipeWaitingItem(
          key: 'recipeWaiting.comments',
          text: l.recipeWaitingComments(unread),
          actionLabel: l.commonView,
          onAction: () {
            Navigator.of(sheetContext).maybePop();
            unawaited(_scrollTo(widget.commentsKey));
          },
        ),
    ];
  }

  String _mineText(AppLocalizations l, RecipeSuggestion s) {
    final until = ContentTimeLabels.dateLabel(l, s.expiresAt, clock.now());
    return switch (s.status) {
      RecipeSuggestionStatus.pending => l.recipeWaitingMinePending(until),
      RecipeSuggestionStatus.accepted => l.recipeWaitingMineAccepted,
      RecipeSuggestionStatus.dismissed => l.recipeWaitingMineDismissed(until),
    };
  }

  String _conflictText(AppLocalizations l, ConflictEvent event) {
    if (event.entity == ConflictEntity.recipeShared) {
      return l.conflictBannerTitleSuggestion;
    }
    if (event.origin == ConflictOrigin.queue) {
      return l.recipeWaitingConflictOtherDevice;
    }
    final name = knownStoredName(
      event.remoteValue.lastEditedByDisplayName,
    ).orEmpty();
    return name.isEmpty
        ? l.recipeWaitingConflictUnnamed
        : l.recipeWaitingConflict(name);
  }

  Future<void> _onShare(SocialRequest request, String name) async {
    if (offerAccountIfGuest(context, GuestAccountReason.share)) return;
    final ok = await ServiceLocator.get<RecipeShareRequestModule>()
        .acceptRecipeShareRequest(request);
    if (!mounted) return;
    if (ok) {
      // Q4-01: a confirmation carries Stäng.
      SnackBarUtils.showSuccess(
        context,
        context.l10n.recipeShareRequestShared(name),
      );
      _changed(() => _shareOpen = false);
    } else {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.recipeShareRequestShareFailed(name),
        action: FailureAction.retry(() => _onShare(request, name)),
      );
    }
  }

  Future<void> _scrollTo(GlobalKey key) async {
    final duration = AppMotion.standard.respectingMotion(context);
    if (key.currentContext == null) {
      // The sliver list has not built that far down yet.
      final position = Scrollable.maybeOf(context)?.position;
      if (position == null) return;
      position.jumpTo(position.maxScrollExtent);
      await WidgetsBinding.instance.endOfFrame;
    }
    final target = key.currentContext;
    if (target == null || !target.mounted) return;
    await Scrollable.ensureVisible(
      target,
      duration: duration,
      curve: AppMotion.curve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final social = widget.isOwner
        ? context.watch<SocialRecipeViewModel>()
        : null;
    final count = RecipeWaitingCount.of(
      suggestions: _kept.length + (_newestMine == null ? 0 : 1),
      shareRequestPending: _sharePending,
      comments: social == null
          ? const []
          : social.topLevelComments
                .where((c) => c.recipeId == widget.recipeId)
                .toList(),
      ownUserId: _uid,
      lastSeen: _lastSeen,
      conflict: _conflict != null,
    );
    return RecipeWaitingRow(
      count: count,
      onTap: _openSheet,
      people: _people(),
    );
  }
}
