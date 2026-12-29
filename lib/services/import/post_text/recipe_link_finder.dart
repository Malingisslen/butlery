import 'package:butlery/core/bootstrap/handlers/short_link.dart';
import 'package:butlery/services/import/post_text/recipe_place_phrases.dart';

/// A page a post points to for its recipe.
class RecipeLink {
  const RecipeLink(this.url, {required this.holdsWholeRecipe});

  final String url;

  /// The post says that the whole recipe is on the page, so what the post
  /// itself holds is a part of it.
  final bool holdsWholeRecipe;
}

/// Finds the recipe page a post links to, and tells when a post says that
/// its recipe is somewhere else.
abstract final class RecipeLinkFinder {
  /// The one link worth following, or null. A link the post says holds the
  /// whole recipe wins over an earlier one that is only near the word.
  static RecipeLink? find(String text) {
    RecipeLink? near;
    for (final row in _linkRows(text)) {
      final own = row.words;
      final cue = _recipeWord.hasMatch(own) || _recipeWord.hasMatch(row.url);
      final above = _recipeWord.hasMatch(row.above);
      if (!cue && !above) continue;
      if (_otherThing.hasMatch(own) ||
          (!cue && _otherThing.hasMatch(row.above))) {
        continue;
      }
      if (!_isPage(row.url)) continue;
      if (row.saysWhole) return RecipeLink(row.url, holdsWholeRecipe: true);
      near ??= RecipeLink(row.url, holdsWholeRecipe: false);
    }
    return near;
  }

  /// Whether the post says that the whole recipe is not in its own text: at
  /// a link, also one [find] will not follow, or at a place it names. What
  /// the text holds is then a part, never the recipe.
  ///
  /// A phrase has to say where the recipe is ("finns på bloggen", "in my
  /// bio"). "Try this full recipe video" and "prova hela receptet och skriv en
  /// kommentar" do not. When in doubt the text is read: wrongly sent
  /// elsewhere, the user loses a recipe that was there.
  static bool saysRecipeIsElsewhere(String text) =>
      _linkRows(text).any((row) => row.saysWhole) ||
      text.split('\n').any(RecipePlacePhrases.isElsewhere);

  /// Whether [url] may lead to a recipe page: not a shop, an affiliate link, a
  /// shortener, a social app or a link collection.
  static bool isRecipePage(String url) =>
      _isPage(url.replaceFirst(_trailing, ''));

  static final _below = RecipePlacePhrases.below;

  static final _linkWord = RegExp(r'länk|link', caseSensitive: false);

  static Iterable<_LinkRow> _linkRows(String text) sync* {
    final lines = text.split(RegExp(r'\r\n?|\n'));
    for (var i = 0; i < lines.length; i++) {
      final links = _link.allMatches(lines[i]).toList();
      if (links.isEmpty) continue;
      var j = i - 1;
      // One blank line between "Full recipe:" and its link is common.
      if (j >= 0 && lines[j].trim().isEmpty) j--;
      final above = j >= 0 && !_link.hasMatch(lines[j]) ? lines[j].trim() : '';
      for (final m in links) {
        yield _LinkRow(
          url: m.group(0)!.replaceFirst(_trailing, ''),
          words: lines[i].replaceAll(_link, ' ').trim(),
          above: above,
        );
      }
    }
  }

  static final _link = RegExp(r'https?://[^\s<>"”“]+', caseSensitive: false);
  static final _trailing = RegExp(r'[.,;:!?…)\]}»’]+$');

  static final _recipeWord = RegExp(
    r'recept|recipe|ingrediens|ingredient',
    caseSensitive: false,
  );

  // More recipes, a book, or the pan in the picture: not this dish's page.
  static final _otherThing = RegExp(
    r'(?:fler|andra|mina|alla|more|other|all\s+my)\s+(?:\S+\s+){0,2}'
    r'(?:recept|recipe)|'
    r'kokbok|receptbok|cook\s*book|recipe\s*book|e-?bok|e-?book|nyhetsbrev|'
    r'newsletter|equipment|utrustning|köp\s|buy\s|shop\s',
    caseSensitive: false,
  );

  static final _whole = RegExp(
    r'(?:hela|fullständig\w*|komplett\w*|utförlig\w*|skrivna)\s+'
    r'(?:\S+\s+)?(?:recept|beskrivning|ingrediens|instruktion)|'
    r'recept(?:et)?\s*(?:finns|hittar\s+du|hittas|ligger|får\s+du|här|:|på\s+'
    r'(?:min|vår|mitt|vårt)?\s*(?:blogg|hemsid|sajt|webb|sida))|'
    r'(?:full|complete|whole|entire|printable|written|detailed)\s+'
    r'(?:\S+\s+)?(?:recipe(?!\s+(?:video|film|tutorial))|ingredient|'
    r'instruction|measurement)|'
    r'(?:get|find|grab|see|view|print)\s+the\s+(?:\S+\s+)?recipe|'
    r'recipe\s*(?:is\s+|can\s+be\s+found\s+)?(?:here|at|on\s+(?:my|our|the)|:)|'
    r'exact\s+(?:measurement|amount|quantit)',
    caseSensitive: false,
  );

  static bool _isPage(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return false;
    }
    // A shared recipe is opened as a copy, never read as a web page (BUT-681).
    if (recipeLinkCodeIn(url) != null) return false;
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    if (_notPages.any((h) => host == h || host.endsWith('.$h'))) return false;
    final labels = host.split('.');
    if (labels.any(_notPageNames.contains)) return false;
    final path = [
      for (final s in uri.pathSegments)
        if (s.isNotEmpty) s.toLowerCase(),
    ];
    // A site's front page holds no recipe of its own.
    if (path.isEmpty) return uri.query.isNotEmpty;
    return !path.any(_shopFolders.contains);
  }

  static const _shopFolders = {
    'shop', 'store', 'butik', 'product', 'products', 'produkt', //
    'produkter', 'cart', 'collections',
  };

  /// Sites with a country ending, matched on the name.
  static const _notPageNames = {
    'amazon', 'pinterest', 'ebay', 'etsy', 'shop', 'store', 'butik', //
    'myshopify', 'youtube', 'youtube-nocookie',
  };

  static const _notPages = {
    // Social apps and chats.
    'youtu.be', 'instagram.com', 'instagr.am', 'tiktok.com', 'facebook.com', //
    'fb.com', 'fb.me', 'fb.watch', 'twitter.com', 'x.com', 'threads.net',
    'threads.com', 'pin.it', 'snapchat.com', 'discord.gg', 'discord.com',
    'patreon.com', 'twitch.tv', 'whatsapp.com', 'wa.me', 't.me',
    'telegram.me', 'linkedin.com', 'reddit.com', 'bsky.app', 'vimeo.com',
    // Music, apps, files, money.
    'spotify.com', 'music.apple.com', 'podcasts.apple.com', 'apps.apple.com',
    'play.google.com', 'drive.google.com', 'docs.google.com', 'forms.gle',
    'dropbox.com', 'epidemicsound.com', 'artlist.io', 'paypal.com',
    'paypal.me', 'ko-fi.com', 'buymeacoffee.com', 'gofundme.com',
    // Shops and paid links.
    'a.co', 'amzn.to', 'amzn.eu', 'walmart.com', 'target.com', 'ikea.com',
    'adlibris.com', 'bokus.com', 'cdon.se', 'cdon.com', 'kitchentime.se',
    'cervera.se', 'bagarenochkocken.se', 'liketk.it', 'ltk.app',
    'shopltk.com', 'shopstyle.it', 'shopmy.us', 'awin1.com',
    'adtraction.com', 'howl.me', 'rstyle.me',
    // Shorteners: where they lead cannot be seen beforehand.
    'bit.ly', 'bitly.com', 'tinyurl.com', 't.co', 'goo.gl', 'ow.ly',
    'is.gd', 'v.gd', 'buff.ly', 'rebrand.ly', 'cutt.ly', 'shorturl.at',
    'rb.gy', 'tiny.cc', 'lnkd.in', 'geni.us', 's.id', 't.ly', 'dub.sh',
    'short.io', 'trib.al', 'spoti.fi', 'bityl.co', 'urlz.fr', 'l.ead.me',
    // Link collections.
    'linktr.ee', 'linktree.com', 'beacons.ai', 'beacons.page', 'bio.link',
    'linkin.bio', 'lnk.bio', 'campsite.bio', 'taplink.cc', 'msha.ke',
    'solo.to', 'allmylinks.com', 'carrd.co', 'stan.store', 'hoo.be',
    'komi.io', 'snipfeed.co', 'flow.page', 'koji.to', 'withkoji.com',
    'many.link', 'bio.site', 'tap.bio', 'direct.me', 'linkpop.com',
    'lynk.id', 'milkshake.app',
  };
}

class _LinkRow {
  const _LinkRow({required this.url, required this.words, required this.above});

  final String url;

  /// The row without its links.
  final String words;

  /// The row before it, when that one holds no link of its own.
  final String above;

  static final _aWord = RegExp(r'[a-zåäö]{2,}', caseSensitive: false);

  /// "Full recipe: <link>", or "Hela receptet:" over a row that is nothing
  /// but the link. A row with its own words speaks for itself.
  ///
  /// "Hela receptet nedan! Min blogg: <link>" says that the text holds it.
  bool get saysWhole => _aWord.hasMatch(words)
      ? _saysWhole(words) &&
            (!RecipeLinkFinder._below.hasMatch(words) ||
                RecipeLinkFinder._linkWord.hasMatch(words))
      : _saysWhole(above);

  static bool _saysWhole(String line) =>
      RecipeLinkFinder._whole.hasMatch(line) &&
      !RecipeLinkFinder._otherThing.hasMatch(line);
}
