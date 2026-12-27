/// Extracted from `RecipeSectionDetector` (BUT-1714) so the heading heuristic's
/// two vocabularies sit together, off the detector's own line budget (it sits
/// just over 500 with an allowlist entry). Behaviour-preserving for
/// [genericBlockMarkers] — the set is moved verbatim.
library;

class HeadingWordLists {
  const HeadingWordLists._();

  /// Generic ingredient/instruction block markers that are NOT component
  /// groups (checked colon-stripped + lowercased). Mirrors the anchored header
  /// regexes the Swedish line classifier used before it delegated to the
  /// detector, so consolidation stays behaviour-equivalent — e.g. "Metod:" /
  /// "Så gör du:" clear the group instead of becoming one. Kept separate from
  /// `isInstructionHeader` (a loose `contains` check with other callers) to
  /// avoid changing multi-recipe splitting behaviour.
  static const genericBlockMarkers = {
    ...ingredientBlockMarkers,
    ...instructionBlockMarkers,
  };

  /// The [genericBlockMarkers] that open the ingredient block.
  static const ingredientBlockMarkers = {
    'ingrediens',
    'ingredienser',
    'ingredienserna',
    'du behöver',
    'detta behövs',
    'det här behöver du',
  };

  /// The [genericBlockMarkers] that open the instructions.
  static const instructionBlockMarkers = {
    'gör så här',
    'så gör du',
    'så här gör du',
    'instruktion',
    'instruktioner',
    'tillagning',
    'tillagningssätt',
    'tillredning',
    'framställning',
    'steg',
    'metod',
    ...nordicMethodHeadings,
  };

  /// Whether [line] is one of the [instructionBlockMarkers] and nothing more.
  static bool isMethodHeading(String line) => instructionBlockMarkers.contains(
    line.trim().toLowerCase().replaceFirst(_headingEnd, ''),
  );

  static final _headingEnd = RegExp(r'\s*[:.]$');

  /// The [instructionBlockMarkers] in Norwegian and Danish.
  static const nordicMethodHeadings = {
    'fremgangsmåte',
    'framgangsmåte',
    'slik gjør du',
    'slik gjør du det',
    'fremgangsmåde',
    'sådan gør du',
    'tilberedning',
  };

  /// Bare Swedish words that ARE the gluten source, in the exact form a lone
  /// ingredient line uses. Compounds ending in "-mjöl" are covered by the
  /// suffix rule in [isBareGlutenWord] rather than enumerated here.
  ///
  /// Deliberately gluten-only, not all fourteen EU allergens: this is the set
  /// where the "heading" reading is implausible (no Swedish recipe groups its
  /// components under "Råg:") while the miss is a coeliac-relevant one.
  static const bareGlutenWords = {
    'mjöl',
    'vete',
    'matvete',
    'råg',
    'korn',
    'havre',
    'havregryn',
    'vetekli',
    'vetegroddar',
    'dinkel',
    'mannagryn',
    'ströbröd',
    'bulgur',
    'couscous',
    'semolina',
    'malt',
    'öl',
  };

  /// True when [label] is a LONE gluten word — the whole label, not a token
  /// inside a phrase. Multi-word labels ("Till degen") are headings and are
  /// left alone; only a bare word can be the ambiguous quantity-less
  /// ingredient row this guards.
  static bool isBareGlutenWord(String label) {
    final word = label.trim().toLowerCase();
    if (word.isEmpty || word.contains(_whitespace)) return false;
    return bareGlutenWords.contains(word) || word.endsWith('mjöl');
  }

  /// Hoisted: [isBareGlutenWord] runs once per line of every imported recipe,
  /// and again per line per block in MultiRecipeSplitter.
  static final _whitespace = RegExp(r'\s');

  /// Foods named in two letters. Any other word this short is what a photo's
  /// reading cut loose ("av", "ml"), so a row this short stays only when it is
  /// listed here (BUT-2636).
  static const _twoLetterFoods = {'öl', 'ål', 'te', 'is', 'id', 'æg', 'øl'};

  static bool isTwoLetterFood(String text) => _twoLetterFoods.contains(
    text.toLowerCase().replaceAll(_edgePunctuation, ''),
  );

  static final _edgePunctuation = RegExp(
    r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$',
    unicode: true,
  );

  /// Whole-line headings after which a web or magazine page stops being the
  /// recipe (BUT-2455). Whole line only: "Kommentar: koka gärna längre" is the
  /// author's own note, and "Se kommentarer i appen" is a step.
  static const recipeEndHeadings = {
    'kommentarer',
    'kommentar',
    'fler recept',
    'liknande recept',
    'du kanske också gillar',
    'om författaren',
    'lämna en kommentar',
    'skriv en kommentar',
  };

  /// Line openings ("Fler recept från oss", "Prenumerera – 3 nummer för 99 kr").
  static const recipeEndLeads = [
    'fler recept',
    'mer från',
    'prenumerera',
    'du kanske också gillar',
    'visa alla',
    'gillade du',
  ];

  /// The [recipeEndLeads] that can be a button or an ad inside the recipe
  /// (BUT-2633).
  static const _buttonLeads = [
    'mer från',
    'prenumerera',
    'visa alla',
    'gillade du',
  ];

  /// Whether [line] can stand in the middle of a recipe although
  /// [recipeTrailerKind] says the recipe ends there. The line itself is page
  /// text either way.
  static bool canStandInsideRecipe(String line) {
    final lower = line.trim().toLowerCase();
    return _buttonLeads.any((lead) => _opensWith(lower, lead)) &&
        !lower.contains('kommentar');
  }

  /// Whole-line headings of a box that interrupts the page — it can stand
  /// beside the method in a two-column photo, so the method may continue
  /// after it.
  static const recipeBoxHeadings = {
    'näringsvärde',
    'näringsvärden',
    'näringsinnehåll',
    'visste du att',
  };

  static const recipeBoxLeads = ['visste du att'];

  /// The kind of page text [line] opens, or null when it is recipe text.
  static RecipeTrailerKind? recipeTrailerKind(String line) {
    final lower = line.trim().toLowerCase();
    if (lower.isEmpty) return null;
    final heading = lower
        .replaceFirst(_trailingColon, '')
        .replaceFirst(_trailingParenthetical, '')
        .replaceFirst(_perSuffix, '')
        .trim();
    if (recipeEndHeadings.contains(heading)) return RecipeTrailerKind.end;
    if (recipeBoxHeadings.contains(heading)) return RecipeTrailerKind.box;
    if (recipeEndLeads.any((lead) => _opensWith(lower, lead)) ||
        _commentByline.hasMatch(lower) ||
        _socialBar.hasMatch(lower)) {
      return RecipeTrailerKind.end;
    }
    if (recipeBoxLeads.any((lead) => _opensWith(lower, lead)) ||
        _energyRow.hasMatch(lower) ||
        _nutrientRow.hasMatch(lower)) {
      return RecipeTrailerKind.box;
    }
    return null;
  }

  /// Whole lines of web or magazine page around a recipe — buttons, a
  /// breadcrumb, a rating, an issue number, a cookie banner (BUT-2455).
  /// Whole-line only: "Dela degen i 12 bitar" is a step.
  static bool isPageFurniture(String line) {
    final lower = line.trim().toLowerCase();
    return pageFurniture.contains(lower) ||
        _pageButtonRow.hasMatch(lower) ||
        _shareOn.hasMatch(lower) ||
        _breadcrumb.hasMatch(lower) ||
        _rating.hasMatch(lower) ||
        _published.hasMatch(lower) ||
        _issueNumber.hasMatch(lower) ||
        _cookieBanner.hasMatch(lower) ||
        _storeOffer.hasMatch(lower) ||
        isShopChrome(lower) ||
        isSocialChrome(lower);
  }

  /// Whole lines of a social-media screenshot around a post: the like row,
  /// the follow button, the "more" toggle, the post's age, the comment
  /// count, the action bar. Whole-line only: "mer smör" is a step.
  static bool isSocialChrome(String line) {
    final lower = line.trim().toLowerCase();
    return socialChrome.contains(lower) ||
        _likedBy.hasMatch(lower) ||
        _likeCount.hasMatch(lower) ||
        _postAge.hasMatch(lower) ||
        _commentCount.hasMatch(lower) ||
        _socialBar.hasMatch(lower);
  }

  static const socialChrome = {
    'följ',
    'följer',
    'följ dig',
    'följer dig',
    'mer',
    'mindre',
    'visa mer',
    'läs mer',
    '… mer',
    '... mer',
    '...mer',
    'visa alla kommentarer',
    'lägg till en kommentar',
    'lägg till en kommentar…',
    'lägg till en kommentar...',
    'originalljud',
  };

  // "Gillas av anna_k och 12 andra", "Gillas av anna_k". One handle, so
  // "Gillas av hela familjen, servera med ris" is a line of the post.
  static final _likedBy = RegExp(
    r'^gillas av \S+(?: och (?:\S+|\d[\d\s]* andra))?$',
  );

  // "1 234 gillningar", "12 gilla-markeringar".
  static final _likeCount = RegExp(
    r'^\d[\d\s.]*\s*(?:gillningar|gilla-markeringar|likes)$',
  );

  // "För 6 dagar sedan", "3 timmar sedan".
  static final _postAge = RegExp(
    r'^(?:för\s+)?\d+\s*(?:sek|min|tim|dag|veck|månad|år)[a-zåäö]*\s+sedan$',
  );

  // "Visa alla 12 kommentarer".
  static final _commentCount = RegExp(r'^visa (?:alla )?\d+ kommentarer$');

  /// A lone lowercase account name ("anna_k", "@matglad.anna"): letters,
  /// digits, underscores and dots, no spaces, at most 30 characters.
  static bool looksLikeHandle(String line) {
    var t = line.trim();
    if (t.startsWith('@')) t = t.substring(1);
    return t.length <= 30 && _handle.hasMatch(t);
  }

  static final _handle = RegExp(r'^[a-z_][a-z0-9_.]*$');

  /// "För 6 dagar sedan", "26 juli" — the line a social app prints under a
  /// caption.
  static bool isPostAge(String line) {
    final lower = line.trim().toLowerCase();
    return _postAge.hasMatch(lower) || _postDate.hasMatch(lower);
  }

  static final _postDate = RegExp(
    r'^\d{1,2}\s+(?:januari|februari|mars|april|maj|juni|juli|augusti|'
    r'september|oktober|november|december)(?:\s+\d{4})?$',
  );

  /// A date with its year alone on the line. Without the year it proves
  /// nothing: "3 mars" is also three chocolate bars.
  static bool isDatedLine(String line) =>
      isDateLine(line) && _endsWithYear.hasMatch(line.trim());

  static final _endsWithYear = RegExp(r'\d{4}\.?$');

  /// A date alone on its line, with or without a year or a full stop.
  static bool isDateLine(String line) => _postDate.hasMatch(
    line.trim().toLowerCase().replaceFirst(RegExp(r'\.$'), ''),
  );

  /// The frame a food shop's site or app puts around a recipe: the shop's own
  /// name, the menu, its buttons, its app's advert and the browser's address.
  /// Whole lines only: "100 g jordnötter (skriv upp på inköpslistan)" is a row.
  /// A reader spells a button's icon as one stray character ("9 Spara",
  /// "L Handla online").
  static bool isShopChrome(String line) {
    final lower = line.trim().toLowerCase();
    final label = lower.replaceFirst(_strayIcon, '');
    return _shopName.hasMatch(lower) ||
        _shopButtons.contains(label) ||
        (label != lower && pageFurniture.contains(label)) ||
        _shoppingList.hasMatch(lower) ||
        _shopApp.hasMatch(lower) ||
        _pageAddress.hasMatch(lower);
  }

  static final _strayIcon = RegExp(r'^[^\s]\s+');

  static final _shopName = RegExp(
    r'^(?:meny\s+)?(?:ica(?:\s+(?:kvantum|nära|supermarket|maxi)\b.*)?'
    r'|stora coop\b.*|coop|willys|willys hemma|hemköp|city gross|lidl)$',
  );

  static const _shopButtons = {
    'meny',
    'logga in',
    'handla online',
    'börja handla',
    'välj butik',
    'välj din butik',
    'byt butik',
    'vilken är din butik?',
  };

  // "Lägg i inköpslista", "Ha med dig inköpslistan överallt med".
  static final _shoppingList = RegExp(
    r'^(?:(?:lägg (?:till )?i|spara (?:i|till)) (?:din )?inköpslistan?'
    r'|ha med dig inköpslistan överallt(?: med)?)$',
  );

  // "ica.se/recept/pannkakor", "t % ica.se/recept/…": the address bar, its
  // icons read as stray characters. Known endings only, since "salt.peppar"
  // has the shape of an address.
  static final _pageAddress = RegExp(
    r'^(?:[^\s\d]{1,2}\s+){0,2}(?:https?://)?(?:[a-z0-9-]+\.)+'
    r'(?:se|nu|com|net|org|info|eu|dk|no|fi|co\.uk)(?:/\S*)?$',
  );

  // "ICA-appen", "Läs mer om ICA-appen".
  static final _shopApp = RegExp(
    r'^(?:läs mer om\s+)?(?:ica|coop|willys|hemköp|lidl)-appen$',
  );

  /// A line only a social app prints. Narrower than [isSocialChrome], whose
  /// "läs mer" and "visa mer" stand on recipe sites too.
  static bool isPostSign(String line) {
    final lower = line.trim().toLowerCase();
    return _postSigns.contains(lower) ||
        _likedBy.hasMatch(lower) ||
        _likeCount.hasMatch(lower) ||
        _commentCount.hasMatch(lower);
  }

  static const _postSigns = {
    'följer',
    'följ dig',
    'följer dig',
    'visa alla kommentarer',
    'lägg till en kommentar',
    'lägg till en kommentar…',
    'lägg till en kommentar...',
    'originalljud',
  };

  /// An account name that is no plain word, abbreviation ("ca.") or web
  /// address: the browser's "ica.se" is also lowercase and alone.
  static bool isCertainHandle(String line) =>
      looksLikeHandle(line) &&
      _handleMark.hasMatch(line) &&
      !_webAddress.hasMatch(line.trim());

  static final _handleMark = RegExp(r'[@_0-9]|\.(?=[a-z0-9])');
  static final _webAddress = RegExp(r'\.(?:se|com|nu|net|org|no|dk|fi)$');

  /// A status bar's clock ("10:55", "9.41") — whole line only.
  static bool isClockTime(String line) => _clock.hasMatch(line.trim());

  static final _clock = RegExp(r'^\d{1,2}[:.]\d{2}$');

  static const pageFurniture = {
    'hoppa till recept',
    'hoppa till receptet',
    'skriv ut',
    'skriv ut recept',
    'skriv ut receptet',
    'spara',
    'spara recept',
    'spara receptet',
    'dela',
    'dela receptet',
    'annons',
    'annons:',
    'följ',
    'gilla',
    'början på sidans innehåll',
    'hoppa till innehåll',
    'hoppa till innehållet',
    'hoppa till huvudinnehåll',
    'gå till innehållet',
    'skip to content',
  };

  // "Dela   Spara   Skriv ut", "Spara · Skriv ut".
  static final _pageButtonRow = RegExp(
    r'^(?:dela|spara|skriv ut|följ|gilla)'
    r'(?:\s*[·•|]?\s*(?:dela|spara|skriv ut|följ|gilla))+$',
  );

  static final _shareOn = RegExp(r'^dela på [a-z]+$');

  // "Startsida > Recept > Vegetariskt". No digits: "200 grader > låt stå" is
  // a step.
  static final _breadcrumb = RegExp(
    r'^[^>›»\d]{1,30}(?:\s[>›»]\s[^>›»\d]{1,30})+$',
  );

  static final _rating = RegExp(
    r'^(?:[★☆]+\s*(?:\(\d+\))?'
    r'|\d(?:[,.]\d)?\s*av\s*5(?:\s*\(\d+\s*röst(?:er)?\))?'
    r'|\(?\d+\s*röst(?:er)?\)?)$',
  );

  // "Publicerad 2023-11-02 · Uppdaterad 2024-01-15".
  static final _published = RegExp(r'^(?:publicerad|uppdaterad)\s+\d');

  // "Nummer 4 2024".
  static final _issueNumber = RegExp(r'^nummer\s+\d+(?:\s*[/,]?\s*\d{4})?$');

  // A shop's offer printed beside a magazine recipe ("Köp 3 betala för 2 på
  // all pasta"). It names a food, so it would pass as a row.
  static final _storeOffer = RegExp(r'^köp \d+,? betala för \d+');

  static final _cookieBanner = RegExp(
    r'^(?:vi använder (?:cookies|kakor) för att .*|(?:godkänn|acceptera) (?:alla )?(?:cookies|kakor))$',
  );

  static bool _opensWith(String lower, String lead) =>
      lower.startsWith(lead) &&
      (lower.length == lead.length || !_letter.hasMatch(lower[lead.length]));

  static final _letter = RegExp('[a-zåäöé0-9]');
  static final _trailingColon = RegExp(r'\s*:$');
  static final _trailingParenthetical = RegExp(r'\s*\([^)]*\)$');
  static final _perSuffix = RegExp(r'\s+per\s+[a-zåäö0-9 ]+$');

  // "Anna skrev: Supergod!" — a reader's comment under the recipe.
  static final _commentByline = RegExp(
    r'^[a-zåäö][a-zåäö0-9_.\-]*(?: [a-zåäö][a-zåäö\-]*)? skrev:',
  );

  // "Gilla · Kommentera · Dela" — a post's action bar. A lone "Dela" is not
  // one.
  static final _socialBar = RegExp(
    r'^(?:gilla|kommentera|dela|spara|svara)'
    r'(?:\s*[·•|]\s*(?:gilla|kommentera|dela|spara|svara))+$',
  );

  // "Per portion: ca 320 kcal".
  static final _energyRow = RegExp(
    r'^(?:per portion\s*:?\s*)?(?:ca\s*)?\d+(?:[,.]\d+)?\s*(?:kcal|kj)$',
  );

  // "Protein 42 g", "Fett: 18 g", "Protein 6 g, Fett 18 g". Salt and sugar do
  // not OPEN a box — "Socker 100 g" can be an ingredient row written name
  // first — but they continue one, because a box runs until the method does.
  static const _nutrient =
      r'(?:energi|kalorier|protein|kolhydrater|mättat fett|fett|'
      r'(?:kost)?fibr?er)';
  static const _amount =
      r'\s*:?\s*(?:ca\s*)?\d+(?:[,.]\d+)?\s*(?:kcal|kj|g|mg)';
  static final _nutrientRow = RegExp(
    '^$_nutrient$_amount'
    r'(?:\s*,\s*[a-zåäö ]+'
    '$_amount)*\$',
  );
}

/// What a page heading after the recipe means for the lines below it.
enum RecipeTrailerKind {
  /// The recipe is over: comments, related recipes, the author's bio.
  end,

  /// A box beside the recipe (nutrition, a fact box): the method may resume.
  box,
}
