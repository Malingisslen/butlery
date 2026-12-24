import 'dart:async';

import 'package:butlery/services/search/typo_search.dart';
import 'package:firebase_core/firebase_core.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/tagging/cookbook_ordering.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';

enum RecipeShareChoice { copy, invite }

enum RecipeShareTab { friends, groups }

/// The server's limits for one send (`recipe-recipients.ts`).
const int kMaxGroupsPerInvite = 10;
const int kMaxFriendsPerInvite = 50;
const int kMaxInviteMessageLength = 500;

/// What a sent invitation is reported as. Nothing here says who in a group was
/// reached or left out.
class RecipeInviteReceipt {
  const RecipeInviteReceipt({
    required this.sentNames,
    required this.skippedNames,
    required this.groupSent,
    required this.full,
    required this.invitedGroups,
  });

  /// The friends picked by name who were invited.
  final List<String> sentNames;

  /// The friends picked by name who were not, whatever the reason.
  final List<String> skippedNames;
  final int groupSent;
  final int full;
  final bool invitedGroups;
}

enum RecipeInviteFailure { offline, failed }

/// The share sheet for one recipe of the user's own (BUT-2660): a copy, or an
/// invitation to the recipe itself.
class RecipeShareViewModel extends BaseViewModel {
  RecipeShareViewModel({
    required this.recipe,
    required FriendsReader friends,
    required FriendsSession session,
    required UnifiedRecipeService recipes,
    required this.copies,
    bool Function()? isOnline,
  }) : _friends = friends,
       _session = session,
       _recipes = recipes,
       _isOnline = isOnline ?? _alwaysOnline {
    unawaited(load());
  }

  factory RecipeShareViewModel.fromServices(Recipe recipe) =>
      RecipeShareViewModel(
        recipe: recipe,
        friends: ServiceLocator.get<FriendsReader>(),
        session: ServiceLocator.get<FriendsSession>(),
        recipes: ServiceLocator.get<UnifiedRecipeService>(),
        copies: ServiceLocator.get<UniversalShareDialogViewModel>(),
        isOnline: () =>
            ServiceLocator.tryGet<OfflineService>()?.isOnline ?? true,
      );

  static bool _alwaysOnline() => true;

  final Recipe recipe;

  /// Sends the copy.
  final UniversalShareDialogViewModel copies;

  final FriendsReader _friends;
  final FriendsSession _session;
  final UnifiedRecipeService _recipes;
  final bool Function() _isOnline;

  RecipeShareChoice _choice = RecipeShareChoice.invite;
  RecipeShareTab _tab = RecipeShareTab.friends;
  String _query = '';
  final Set<String> _friendIds = {};

  /// By group id: the server refuses the same id twice, also under two owners.
  final Map<String, FriendCategory> _groups = {};
  bool _loadingPeople = true;
  bool _peopleUnreadable = false;
  bool _sending = false;

  RecipeShareChoice get choice => _choice;
  RecipeShareTab get tab => _tab;
  String get query => _query;
  bool get loadingPeople => _loadingPeople;
  bool get peopleUnreadable => _peopleUnreadable;
  bool get sending => _sending;
  bool get isInvite => _choice == RecipeShareChoice.invite;

  bool get copyWasOffline => _copyWasOffline;
  bool _copyWasOffline = false;

  Future<void> load() async {
    _loadingPeople = true;
    _peopleUnreadable = false;
    notifyListeners();
    var failed = false;
    try {
      // A sheet opened before the list has loaded would say there are no
      // friends.
      if (!_friends.isInitialized) {
        await _session.initialize();
      } else if (_friends.hasError) {
        await _session.refresh();
      }
    } catch (e) {
      AppLogger.warning('Friends not read for sharing: ${e.runtimeType}');
      failed = true;
    }
    if (isDisposed) return;
    final nothing = _friends.friends.isEmpty && _friends.categoriesList.isEmpty;
    _peopleUnreadable =
        nothing && (failed || _friends.hasError || !_isOnline());
    _loadingPeople = false;
    notifyListeners();
  }

  List<UserProfile> get _allFriends =>
      [..._friends.friends]
        ..sort((a, b) => compareSwedish(a.displayName, b.displayName));

  List<FriendCategory> get _allGroups =>
      [..._friends.categoriesList]
        ..sort((a, b) => compareSwedish(a.name, b.name));

  List<T> _matching<T>(List<T> all, String Function(T) name) {
    final query = _query.trim().toLowerCase();
    return TypoSearch.filter(
      all,
      query,
      exact: (item) => name(item).toLowerCase().contains(query),
      texts: (item) => [name(item)],
    );
  }

  List<UserProfile> get friends => _matching(_allFriends, (f) => f.displayName);

  List<FriendCategory> get groups => _matching(_allGroups, (g) => g.name);

  List<UserProfile> get pickedFriends => [
    for (final friend in _allFriends)
      if (_friendIds.contains(friend.uid)) friend,
  ];

  List<FriendCategory> get pickedGroups =>
      _groups.values.toList()..sort((a, b) => compareSwedish(a.name, b.name));

  bool isFriendPicked(String uid) => _friendIds.contains(uid);

  bool isGroupPicked(FriendCategory group) =>
      _groups[group.id]?.ownerId == group.ownerId;

  bool get atGroupLimit => isInvite && _groups.length >= kMaxGroupsPerInvite;
  bool get overGroupLimit => isInvite && _groups.length > kMaxGroupsPerInvite;
  bool get overFriendLimit =>
      isInvite && pickedFriends.length > kMaxFriendsPerInvite;

  /// Someone no longer among the friends has no chip, and is neither counted
  /// nor sent to.
  int get pickedCount => pickedFriends.length + _groups.length;

  bool get canSend =>
      !_sending && pickedCount > 0 && !overGroupLimit && !overFriendLimit;

  void choose(RecipeShareChoice choice) {
    _choice = choice;
    notifyListeners();
  }

  void showTab(RecipeShareTab tab) {
    _tab = tab;
    _query = '';
    notifyListeners();
  }

  void search(String query) {
    _query = query;
    notifyListeners();
  }

  void toggleFriend(String uid) {
    if (!_friendIds.remove(uid)) _friendIds.add(uid);
    notifyListeners();
  }

  void toggleGroup(FriendCategory group) {
    if (isGroupPicked(group)) {
      _groups.remove(group.id);
    } else if (_groups.containsKey(group.id) || !atGroupLimit) {
      _groups[group.id] = group;
    }
    notifyListeners();
  }

  /// The receipt, or why nothing was sent.
  Future<(RecipeInviteReceipt?, RecipeInviteFailure?)> invite(
    String message,
  ) async {
    if (!canSend) {
      notifyListeners();
      return (null, null);
    }
    if (!_isOnline()) return (null, RecipeInviteFailure.offline);
    final names = {
      for (final friend in pickedFriends) friend.uid: friend.displayName,
    };
    final groups = [
      for (final group in _groups.values)
        RecipeInviteGroup(ownerId: group.ownerId, groupId: group.id),
    ];
    final text = message.trim();
    _setSending(true);
    try {
      final result = await _recipes.sendRecipeInvitations(
        recipeId: recipe.id,
        userIds: names.keys.toList(),
        groups: groups,
        message: text.isEmpty ? null : text,
      );
      var groupSent = 0;
      var full = 0;
      for (final count in result.groups.values) {
        groupSent += count.sent;
        full += count.full;
      }
      return (
        RecipeInviteReceipt(
          sentNames: [
            for (final entry in names.entries)
              if (result.sent.containsKey(entry.key)) entry.value,
          ],
          skippedNames: [
            for (final skip in result.skipped) ?names[skip.userId],
          ]..sort(compareSwedish),
          groupSent: groupSent,
          full: full,
          invitedGroups: groups.isNotEmpty,
        ),
        null,
      );
    } on FirebaseException catch (e) {
      AppLogger.warning('Recipe invitation not sent: ${e.code}');
      return (
        null,
        e.code == 'unavailable'
            ? RecipeInviteFailure.offline
            : RecipeInviteFailure.failed,
      );
    } catch (e) {
      AppLogger.warning('Recipe invitation not sent: ${e.runtimeType}');
      return (null, RecipeInviteFailure.failed);
    } finally {
      _setSending(false);
    }
  }

  /// False when it was not shared; [copyWasOffline] or else [copies] then says
  /// why.
  Future<bool> shareCopy(String message) async {
    if (!canSend) return false;
    _copyWasOffline = !_isOnline();
    if (_copyWasOffline) return false;
    final text = message.trim();
    _setSending(true);
    try {
      return await copies.shareRecipe(
        recipe: recipe,
        friendUserIds: [for (final friend in pickedFriends) friend.uid],
        groupIds: _groups.keys.toList(),
        message: text.isEmpty ? null : text,
      );
    } finally {
      _setSending(false);
    }
  }

  void _setSending(bool value) {
    _sending = value;
    if (!isDisposed) notifyListeners();
  }
}
