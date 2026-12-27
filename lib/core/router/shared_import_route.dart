import 'package:butlery/core/bootstrap/handlers/short_link.dart';
import 'package:butlery/core/constants/routes.dart';

/// `settings.arguments` for `Routes.smartImport`, the import box. A plain
/// String argument only prefills the field (BUT-2241).
class SmartImportRouteArgs {
  const SmartImportRouteArgs(
    this.text, {
    this.autoStart = true,
    this.sourceUrl,
    this.ocrConfidence,
    this.continuesImport = false,
  });

  /// A link, or a whole recipe text.
  final String text;
  final bool autoStart;

  /// The link a shared recipe text carried, kept as the recipe's source.
  final String? sourceUrl;

  /// How sure the photo's text reading was (0.0-1.0), when [text] came from a
  /// photo (BUT-928).
  final double? ocrConfidence;

  /// True when the photo import hands its text over: the guest's import count
  /// already holds that import (BUT-920).
  final bool continuesImport;
}

/// Where a shared text lands, and with what.
typedef SharedImportRoute = ({String route, Object arguments});

final _link = RegExp(
  r'https?://[^\s<>"{}|\\^`\[\]]+',
  caseSensitive: false,
);

// Sentence punctuation around a link in a caption ("(https://…).") is not
// part of it.
final _trailingPunctuation = RegExp(r'[.,;:!?)]+$');

/// The first http(s) link in [text], or null.
String? firstLinkIn(String text) => _link
    .firstMatch(text)
    ?.group(0)
    ?.replaceFirst(_markedText, '')
    .replaceFirst(_trailingPunctuation, '');

// What Chrome adds to a link shared with marked text: the text once more.
final _markedText = RegExp(r'#?:~:text=.*$');

// Chrome puts marked text in quotes, with the page's link on the next line.
final _markedShare = RegExp(
  r'^"(.*)"\s*https?://\S+$',
  dotAll: true,
  caseSensitive: false,
);

String _withoutQuotes(String text) =>
    _markedShare.firstMatch(text)?.group(1)?.trim() ?? text;

/// The link [text] should be imported from: one with at most a blurb around it
/// ("Kolla in det här! https://…", a caption with hashtags). Null when there is
/// no link, or when the words around it run to several lines and so are the
/// recipe themselves.
String? importLinkIn(String text) {
  // A recipe link typed without its scheme is still that link (BUT-681).
  if (recipeLinkCodeIn(text) != null) return firstLinkIn(text) ?? text.trim();
  final link = firstLinkIn(text);
  if (link == null || _linesAround(text.trim()) >= _recipeLines) return null;
  return link;
}

/// The code when [text] is a recipe link to open rather than import.
String? recipeLinkCodeOfShared(String text) =>
    recipeLinkCodeIn(importLinkIn(text.trim()));

/// The first link in [text] that may be kept as a recipe's source. A recipe
/// link is not: its code opens the owner's recipe.
String? sourceLinkIn(String text) {
  final link = firstLinkIn(text);
  return recipeLinkCodeIn(link) == null ? link : null;
}

/// A recipe link opens its recipe (BUT-681). Other shared text opens the
/// import box: on the link alone when the words around
/// it are a blurb, otherwise on the whole text with any link kept as the
/// source. Null for blank text.
SharedImportRoute? routeForSharedText(String text, {bool autoStart = true}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final link = importLinkIn(trimmed);
  final code = recipeLinkCodeIn(link);
  if (code != null) return (route: Routes.linkedRecipe, arguments: code);
  return (
    route: Routes.smartImport,
    arguments: SmartImportRouteArgs(
      link ?? _withoutQuotes(trimmed),
      autoStart: autoStart,
      sourceUrl: link == null ? sourceLinkIn(trimmed) : null,
    ),
  );
}

// A title, an ingredient and a step. A share blurb or a caption, hashtags and
// all, is one or two lines.
const _recipeLines = 3;

int _linesAround(String text) => text
    .replaceAll(_link, ' ')
    .split('\n')
    .where((line) => line.trim().isNotEmpty)
    .length;
