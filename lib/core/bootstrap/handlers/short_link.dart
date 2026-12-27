/// Short links (`https://app.butlery.se/s/<code>`, BUT-2462) and the long link a
/// code stands for.
///
/// Any signed-in account can write a `deep_links` document with any
/// `longUrl`, so the long link is a stranger's input: only a link back to our
/// own host is followed.
library;

import 'package:butlery/core/constants/link_hosts.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';

const _hosts = ownLinkHosts;

// `FirebaseDeepLinkRepository` mints eight alphanumerics.
final _code = RegExp(r'^[A-Za-z0-9]{8}$');

/// The code in a short link, or null when [uri] is not one.
String? shortCodeOf(Uri uri) {
  if (uri.scheme != 'https' || !_hosts.contains(uri.host)) return null;
  final segments = uri.pathSegments;
  if (segments.length != 2 || segments.first != 's') return null;
  return _code.hasMatch(segments.last) ? segments.last : null;
}

/// Whether a resolved long link may be routed: https on our own host, and not
/// another short link, so a code cannot point at itself.
bool isRoutableTarget(String longUrl) {
  final uri = Uri.tryParse(longUrl);
  if (uri == null) return false;
  if (uri.scheme != 'https' || !_hosts.contains(uri.host)) return false;
  return uri.pathSegments.firstOrNull != 's';
}

/// The long link behind short link [uri], or null when [uri] is not a short
/// link, the code is unknown, or the long link may not be routed.
Future<String?> resolveShortLink(
  Uri uri, {
  required Future<String?> Function(String code) resolve,
}) async {
  final code = shortCodeOf(uri);
  if (code == null) return null;
  final longUrl = await resolve(code);
  if (longUrl == null || !isRoutableTarget(longUrl)) return null;
  return longUrl;
}

/// The code of an open recipe link (BUT-681), or null when [uri] is not one:
/// `app.butlery.se/s/<code>`, `butlery.se/r/<code>` or its photo's address
/// `butlery.se/r/<code>/bild`. The query is ignored.
String? recipeLinkCodeOf(Uri uri) {
  if (uri.scheme != 'https' || !_hosts.contains(uri.host)) return null;
  final segments = [...uri.pathSegments.where((s) => s.isNotEmpty)];
  final path = uri.host == appLinkHost ? 's' : 'r';
  final photo = path == 'r' && segments.length == 3 && segments.last == 'bild';
  if (!photo && segments.length != 2) return null;
  if (segments.first != path) return null;
  return isRecipeLinkCode(segments[1]) ? segments[1] : null;
}

/// As [recipeLinkCodeOf] for a link a person typed or pasted, which may lack
/// the scheme or say http.
String? recipeLinkCodeIn(String? link) {
  final text = link.orEmpty().trim();
  if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
  final address = text.startsWith(RegExp('https?://', caseSensitive: false))
      ? text.replaceFirst(
          RegExp('^http://', caseSensitive: false),
          'https://',
        )
      : 'https://$text';
  final uri = Uri.tryParse(address);
  return uri == null ? null : recipeLinkCodeOf(uri);
}

final _linkInText = RegExp(
  r'(?:https?://)?(?:[a-z]+\.)?butlery\.se/[rs]/[A-Za-z0-9]{22}\S*',
  caseSensitive: false,
);

/// [text] without any recipe link, for what is written on the device: the code
/// in the link opens the owner's recipe.
String withoutRecipeLinks(String text) => text.replaceAll(_linkInText, '');
