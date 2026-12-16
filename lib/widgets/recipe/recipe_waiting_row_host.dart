import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/realtime/recipe_suggestion_view.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_count.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';

/// Feeds [RecipeWaitingRow] for the owner of a recipe: the pending suggestions,
/// the open share request and the comments written since the owner last had
/// the comments open.
class RecipeWaitingRowHost extends StatefulWidget {
  const RecipeWaitingRowHost({
    super.key,
    required this.recipeId,
    required this.shareRequestPending,
    required this.shareRequestKey,
    required this.commentsKey,
  });

  final String recipeId;

  /// Whether the share-request banner is up and unanswered.
  final bool shareRequestPending;

  /// Where the existing banner and comments section sit, scrolled to on tap.
  final GlobalKey shareRequestKey;
  final GlobalKey commentsKey;

  @override
  State<RecipeWaitingRowHost> createState() => _RecipeWaitingRowHostState();
}

class _RecipeWaitingRowHostState extends State<RecipeWaitingRowHost> {
  static const _store = RecipeCommentSeenStore();

  StreamSubscription<List<RecipeSuggestion>>? _sub;
  List<RecipeSuggestion> _suggestions = const [];
  DateTime? _lastSeen;
  String? _uid;

  @override
  void initState() {
    super.initState();
    _uid = ServiceLocator.get<PermissionService>().currentUserId;
    _sub = ServiceLocator.tryGet<RecipeSuggestionService>()
        ?.watchPendingToMe(widget.recipeId)
        .listen(
          (rows) {
            if (mounted) setState(() => _suggestions = rows);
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
    super.dispose();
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
    if (mounted) setState(() => _lastSeen = seen);
  }

  Future<void> _open() async {
    final stillPending = RecipeSuggestionService.stillKept(_suggestions);
    if (stillPending.isNotEmpty) {
      await RecipeSuggestionView.show(
        context,
        stillPending.first,
        asOwner: true,
      );
      return;
    }
    final key = widget.shareRequestPending
        ? widget.shareRequestKey
        : widget.commentsKey;
    await _scrollTo(key);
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
    final comments = context
        .watch<SocialRecipeViewModel>()
        .topLevelComments
        .where((c) => c.recipeId == widget.recipeId)
        .toList();
    final count = RecipeWaitingCount.of(
      suggestions: RecipeSuggestionService.stillKept(_suggestions).length,
      shareRequestPending: widget.shareRequestPending,
      comments: comments,
      ownUserId: _uid,
      lastSeen: _lastSeen,
    );
    return RecipeWaitingRow(count: count, onTap: _open);
  }
}
