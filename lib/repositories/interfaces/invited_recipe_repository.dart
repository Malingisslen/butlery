import 'package:butlery/models/recipe/received_recipe_invitation.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';

/// Why a person picked by name was not invited. [unavailable] is the server's
/// one word for everything the sender must not be able to tell apart (not a
/// friend, blocked, a recent no), and for any reason this build does not know.
enum RecipeInviteSkipReason {
  self,
  alreadyMember,
  alreadyInvited,
  full,
  unavailable,
}

class RecipeInviteSkip {
  const RecipeInviteSkip(this.userId, this.reason);

  final String userId;
  final RecipeInviteSkipReason reason;
}

/// A social group (`friend_categories`), named by the account it lies under:
/// its id alone is not unique across accounts.
class RecipeInviteGroup {
  const RecipeInviteGroup({required this.ownerId, required this.groupId});

  final String ownerId;
  final String groupId;
}

/// How many a group invitation reached and how many did not fit. The server
/// never says who, or that somebody was left out.
class RecipeInviteGroupCount {
  const RecipeInviteGroupCount({required this.sent, required this.full});

  final int sent;
  final int full;
}

class SendRecipeInvitationsResult {
  const SendRecipeInvitationsResult({
    this.sent = const {},
    this.skipped = const [],
    this.groups = const {},
  });

  /// Invited person to invitation id.
  final Map<String, String> sent;
  final List<RecipeInviteSkip> skipped;

  /// Group id to its numbers.
  final Map<String, RecipeInviteGroupCount> groups;
}

/// How many a shared copy reached. The server never says who, or that somebody
/// was left out.
class RecipeCopiesResult {
  const RecipeCopiesResult({this.people = 0, this.groups = const {}});

  /// Of those picked by name.
  final int people;

  /// Group id to how many it reached who were not picked by name.
  final Map<String, int> groups;

  int get reached => groups.values.fold(people, (sum, count) => sum + count);

  RecipeCopiesResult operator +(RecipeCopiesResult other) => RecipeCopiesResult(
    people: people + other.people,
    groups: {...groups, ...other.groups},
  );
}

class AcceptedRecipeInvitation {
  const AcceptedRecipeInvitation({
    required this.copyId,
    required this.ownerId,
    required this.recipeId,
  });

  /// The document in the user's own `invited_recipes`.
  final String copyId;
  final String ownerId;
  final String recipeId;
}

/// The recipes other people have invited the signed-in user to, and the calls
/// that send, answer and end an invitation (BUT-2660).
///
/// An invited recipe is a [Recipe] with `invitation` set. It belongs to its
/// owner: only what the user adds for themselves can be written here.
abstract class InvitedRecipeRepository {
  /// The recipes the user holds an active copy of, newest yes first. Reads
  /// nothing and answers with an empty list while the gate is off.
  Stream<List<Recipe>> watchActive();

  /// The invitations that wait for the user's answer, newest first. Shares its
  /// listener with the list invitations. Reads nothing and answers with an
  /// empty list while the gate is off.
  Stream<List<ReceivedRecipeInvitation>> watchReceived();

  /// Whom the user has invited, by recipe id; a recipe that nobody is invited
  /// to is not in it. Two listeners for all of the user's recipes together, so
  /// listen once per session (`SentRecipeInvitationsModule`) and not once per
  /// recipe. Reads nothing and answers with an empty map while the gate is off.
  Stream<Map<String, SentRecipeInvitations>> watchSent();

  /// Invites friends, and everyone the server lets through in [groups] the
  /// user is in, to the user's own [recipeId].
  Future<SendRecipeInvitationsResult> send({
    required String recipeId,
    List<String> userIds,
    List<RecipeInviteGroup> groups,
    String? message,
  });

  Future<AcceptedRecipeInvitation> accept(String invitationId);

  /// Gives each of them a copy of the recipe as it is now, one that does not
  /// follow later changes. The server also sends the notice.
  Future<RecipeCopiesResult> shareCopies({
    required String recipeId,
    List<String> userIds,
    List<RecipeInviteGroup> groups,
    String? message,
  });

  /// Says no. Needs a connection, since the server's own time is what the 30
  /// days a no is remembered count from. Throws `ResourceNotFoundException`
  /// when the invitation is no longer there to answer.
  Future<void> decline(String invitationId);

  /// The owner takes back [userId]'s invitation, waiting or accepted.
  Future<void> withdraw({required String recipeId, required String userId});

  /// The owner takes back what still waits for an answer in a group. Those in
  /// it who have said yes keep their access until [withdraw] names them.
  Future<void> withdrawGroup({
    required String recipeId,
    required String groupId,
  });

  /// The invited user leaves, and keeps nothing.
  Future<void> leave({required String recipeId, required String ownerId});

  /// Queues offline. Throws `ResourceNotFoundException` when the server
  /// answers that the copy is gone.
  Future<void> setFavorite(String copyId, {required bool isFavorite});

  /// Replaces the user's own tags on the copy; as [setFavorite].
  Future<void> setPersonalTags(String copyId, List<RecipePersonalTag> tags);

  /// A rename, delete or merge of the user's own tag, on every copy that has
  /// it. Each answers with how many copies that was and, as
  /// `RecipeRepository`'s for own recipes, a rename that fails is logged and
  /// the other two throw. Reads and writes nothing while the gate is off.
  Future<int> renamePersonalTag(String tagId, String newName);
  Future<int> removePersonalTag(String tagId);
  Future<int> replacePersonalTag(
    String fromTagId,
    String toTagId,
    Map<String, dynamic> toTagRichEntry,
  );
}
