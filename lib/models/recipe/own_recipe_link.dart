import 'package:butlery/core/constants/link_hosts.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';

/// The open link the server has just handed out for one of the user's own
/// recipes (BUT-681). Whoever has [url] can read the recipe, so neither field
/// may be logged, stored or sent to analytics.
class OpenedRecipeLink {
  const OpenedRecipeLink({required this.code, required this.url});

  /// Reads the answer of `createRecipeLink`.
  factory OpenedRecipeLink.fromAnswer(Object? answer) {
    final code = answer is Map ? answer['code'] : null;
    final url = answer is Map ? answer['url'] : null;
    if (code is! String || !isRecipeLinkCode(code)) {
      throw const FormatException('recipe link: code');
    }
    final uri = url is String ? Uri.tryParse(url) : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        !ownLinkHosts.contains(uri.host) ||
        uri.pathSegments.lastOrNull != code) {
      throw const FormatException('recipe link: url');
    }
    return OpenedRecipeLink(code: code, url: url as String);
  }

  final String code;
  final String url;

  @override
  String toString() => 'OpenedRecipeLink';
}

/// The user's own row for a recipe, `users/{uid}/recipe_links/{recipeId}`.
///
/// It has no address: handing a link out goes through `createRecipeLink` every
/// time, which keeps an open link's code and notes that it was handed out for
/// the recipe as it is now.
class OwnRecipeLink {
  const OwnRecipeLink({
    required this.code,
    required this.isOpen,
    required this.isBlocked,
  });

  /// Reads the row as `linkWorks` in
  /// `functions/src/recipes/recipe-link-store.ts` does: a `blockedBy` that is
  /// not an empty list keeps readers out.
  factory OwnRecipeLink.fromRow(Map<String, dynamic> row) {
    final code = row['code'];
    final blockedBy = row['blockedBy'];
    return OwnRecipeLink(
      code: code is String && isRecipeLinkCode(code) ? code : null,
      isOpen: row['open'] == true,
      isBlocked: blockedBy is! List || blockedBy.isNotEmpty,
    );
  }

  /// What `reopenCode` takes to turn this same link on again. Null when the
  /// row holds no usable code.
  final String? code;

  /// Whether the owner has the link on. It can be on and blocked at once.
  final bool isOpen;

  /// Whether the server has stopped the link, whatever the owner chose.
  final bool isBlocked;

  /// Whether the link lets anyone in, as far as the row can tell.
  bool get works => isOpen && !isBlocked;

  @override
  String toString() => 'OwnRecipeLink(open: $isOpen, blocked: $isBlocked)';
}

/// Why the user's own link could not be read, opened or closed.
enum OwnRecipeLinkFailure {
  /// Open links are switched off, in the app or on the server: share as if
  /// they did not exist.
  linksOff,

  recipeGone,

  /// Other people have a part in the recipe.
  recipeShared,

  /// The account or its profile is missing or being deleted.
  accountGone,

  /// A moderator has stopped the link, or hidden the user's profile.
  linkBlocked,

  coarseWords,

  /// A guest has to make an account first.
  guest,

  /// The account is under an hour old and its email is not verified.
  accountTooNew,

  /// Refused for the account for another reason, such as an unverified age.
  notAllowed,

  /// Too many links in the last minute or day.
  rateLimited,

  /// The server did not answer. An open or a close may still have gone
  /// through, so the row has to be read again before saying which it was.
  offline,

  signedOut,

  other,
}

class OwnRecipeLinkException implements Exception {
  const OwnRecipeLinkException(this.failure);

  final OwnRecipeLinkFailure failure;

  @override
  String toString() => 'OwnRecipeLinkException(${failure.name})';
}
