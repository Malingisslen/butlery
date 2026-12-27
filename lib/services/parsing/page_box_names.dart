/// What the names of a page's boxes say they hold.
library;

import 'package:html/dom.dart';

/// The box of comments itself, not a post that "has-comments".
bool isCommentBox(Element element) => [
  ...element.classes,
  element.id,
].any((name) => _commentBox.hasMatch(name));

final _commentBox = RegExp(
  r'^(?:(?:comments?|kommentarer)(?:-?(?:area|list|section|wrapper))?|'
  r'wpdiscuz|wpdcom)$',
  caseSensitive: false,
);

bool isComments(Element element) => namesOf(element).any(commentNames.contains);

List<String> namesOf(Element element) =>
    '${element.className} ${element.id}'.toLowerCase().split(_nameParts);

const commentNames = {
  'comment', 'comments', 'kommentar', 'kommentarer', 'kommentarsruta', //
  'wpdiscuz', 'trackbacks', 'pingbacks',
};
const menuNames = {
  'menu', 'meny', 'nav', 'navigation', 'breadcrumb', 'breadcrumbs', //
  'related',
};

/// The boxes a theme puts right under the post: where to share it, and what it
/// is filed under.
const postLinkNames = {
  'sharedaddy', 'share-buttons', 'social-share', //
  'cat-links', 'tags-links', 'tag-links',
};
final _nameParts = RegExp(r'[\s_-]+');

/// What holds nothing a reader of the page sees.
const unseenTags = {
  'head', 'script', 'style', 'noscript', 'template', //
  // A blog's menu on a phone is a list to choose from: "Ost", "Frön".
  'select', 'datalist',
};
