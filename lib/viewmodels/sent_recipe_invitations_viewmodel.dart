import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

enum SentInviteKind { accepted, waiting, group }

/// One row under "Delat med".
class SentInviteRow {
  const SentInviteRow({
    required this.kind,
    required this.id,
    this.name,
    this.avatarUrl,
    this.since,
    this.invitedCount = 0,
  });

  final SentInviteKind kind;

  /// A uid, or a group id for [SentInviteKind.group]. Never shown.
  final String id;

  /// Null when no name is known.
  final String? name;
  final String? avatarUrl;

  /// When an accepted invitation was accepted, if that can be read.
  final DateTime? since;

  /// For a group: how many it reached who are not listed by name.
  final int invitedCount;
}

/// Whom the user has invited to one recipe of their own (BUT-2660).
class SentRecipeInvitationsViewModel extends BaseViewModel {
  SentRecipeInvitationsViewModel({
    required this.recipeId,
    required UnifiedRecipeService recipes,
    FriendsReader? friends,
    ProfileDirectory? profiles,
    bool Function()? isOnline,
    Listenable? connectivity,
  }) : _recipes = recipes,
       _friends = friends,
       _profiles = profiles,
       _isOnline = isOnline ?? _alwaysOnline,
       _connectivity = connectivity {
    _connectivity?.addListener(_changed);
    _friendsSubscription = _friends?.stateStream.listen((_) => _changed());
    _listen();
  }

  factory SentRecipeInvitationsViewModel.fromServices(String recipeId) {
    final offline = ServiceLocator.tryGet<OfflineService>();
    return SentRecipeInvitationsViewModel(
      recipeId: recipeId,
      recipes: ServiceLocator.get<UnifiedRecipeService>(),
      friends: ServiceLocator.tryGet<FriendsReader>(),
      profiles: ServiceLocator.tryGet<ProfileDirectory>(),
      isOnline: () => offline?.isOnline ?? true,
      connectivity: offline,
    );
  }

  static bool _alwaysOnline() => true;

  final String recipeId;
  final UnifiedRecipeService _recipes;
  final FriendsReader? _friends;
  final ProfileDirectory? _profiles;
  final bool Function() _isOnline;
  final Listenable? _connectivity;

  StreamSubscription<SentRecipeInvitations>? _subscription;
  StreamSubscription<Object?>? _friendsSubscription;
  SentRecipeInvitations? _sent;
  bool _failed = false;

  /// Names looked up outside the friends list; null for one that has none.
  final Map<String, ({String name, String? avatarUrl})?> _people = {};

  /// The read failed, or there is no network and nothing to show: offline an
  /// empty answer says nothing about who is invited.
  bool get unreadable => _failed || (!_isOnline() && (_sent?.isEmpty ?? false));

  List<SentInviteRow> get rows {
    final sent = _sent;
    if (sent == null) return const [];
    return [
      for (final invitee in sent.accepted)
        _person(SentInviteKind.accepted, invitee.userId, since: invitee.since),
      for (final invitee in sent.waiting)
        _person(SentInviteKind.waiting, invitee.userId),
      for (final group in sent.groups)
        SentInviteRow(
          kind: SentInviteKind.group,
          id: group.groupId,
          name: _friends?.categoriesList
              .where((c) => c.id == group.groupId)
              .firstOrNull
              ?.name,
          invitedCount: group.invitedCount,
        ),
    ];
  }

  SentInviteRow _person(SentInviteKind kind, String uid, {DateTime? since}) {
    // The row stays so it can be taken back, without the name.
    final blocked = _isBlocked(uid);
    final friend = blocked ? null : _friends?.friendByUid(uid);
    final other = blocked || friend != null ? null : _people[uid];
    final name = friend?.displayName ?? other?.name;
    return SentInviteRow(
      kind: kind,
      id: uid,
      name: (name?.trim().isEmpty ?? true) ? null : name,
      avatarUrl: friend?.avatarUrl ?? other?.avatarUrl,
      since: since,
    );
  }

  bool _isBlocked(String uid) => _friends?.blockedUsers.contains(uid) ?? false;

  void retry() {
    // Names that did not come are asked for again.
    _people.removeWhere((_, person) => person == null);
    _failed = false;
    _sent = null;
    _changed();
    _listen();
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    try {
      _subscription = _recipes
          .watchSentInvitations(recipeId)
          .listen(_take, onError: _fail);
    } catch (e) {
      _fail(e);
    }
  }

  void _take(SentRecipeInvitations sent) {
    _sent = sent;
    _failed = false;
    _changed();
    for (final uid in [
      for (final invitee in sent.accepted) invitee.userId,
      for (final invitee in sent.waiting) invitee.userId,
    ]) {
      if (!_isBlocked(uid) &&
          _friends?.friendByUid(uid) == null &&
          !_people.containsKey(uid)) {
        _people[uid] = null;
        unawaited(_lookUp(uid));
      }
    }
  }

  Future<void> _lookUp(String uid) async {
    try {
      final profile = await _profiles?.getUserProfile(uid);
      if (profile == null || profile.isHidden) return;
      _people[uid] = (
        name: profile.displayName,
        avatarUrl: profile.avatarUrl,
      );
      _changed();
    } catch (e) {
      AppLogger.warning('Name of an invited person not read: ${e.runtimeType}');
    }
  }

  void _fail(Object e) {
    AppLogger.warning('Sent invitations not shown: ${e.runtimeType}');
    _failed = true;
    _changed();
  }

  final Set<(SentInviteKind, String)> _takingBack = {};

  bool isTakingBack(SentInviteRow row) =>
      _takingBack.contains((row.kind, row.id));

  /// False when it could not be taken back. A second ask for the same row while
  /// the first runs does nothing.
  Future<bool> takeBack(SentInviteRow row) async {
    if (!_isOnline()) return false;
    if (!_takingBack.add((row.kind, row.id))) return true;
    _changed();
    try {
      if (row.kind == SentInviteKind.group) {
        await _recipes.withdrawRecipeGroupInvitation(
          recipeId: recipeId,
          groupId: row.id,
        );
      } else {
        await _recipes.withdrawRecipeInvitation(
          recipeId: recipeId,
          userId: row.id,
        );
      }
      return true;
    } catch (e) {
      AppLogger.warning('Invitation not taken back: ${e.runtimeType}');
      return false;
    } finally {
      _takingBack.remove((row.kind, row.id));
      _changed();
    }
  }

  void _changed() {
    if (!isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _connectivity?.removeListener(_changed);
    unawaited(_subscription?.cancel());
    unawaited(_friendsSubscription?.cancel());
    super.dispose();
  }
}
