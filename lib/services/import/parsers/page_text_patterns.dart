part of 'pasted_page_text.dart';

final _capital = RegExp('^[A-ZÅÄÖÉ]');
final _unmeasured = RegExp(
  r'^(?:(?:svart|vit)?peppar|(?:fling|havs?|grov)?salt)(?![a-zåäö])|'
  r'salt\s+och\s+(?:svart|vit)?peppar|efter\s+smak|till\s+servering',
  caseSensitive: false,
);
final _space = RegExp(r'\s+');
final _lowercase = RegExp('^[a-zåäöé]');
final _digit = RegExp(r'[\d½¼¾⅓⅔⅛]');
final _portionWord = RegExp(
  r'^(?:portioner|antal)\s*:?$',
  caseSensitive: false,
);
final _count = RegExp(r'^\d{1,2}(?:\s*[-–]\s*\d{1,2})?$');
final _loneNumber = RegExp(r'^\d{1,2}\.?$');

final _listHeading = RegExp(
  r'^(?:ingredienser|ingredients|(?:det\s+här\s+)?(?:du\s+behöver|behöver\s+du))'
  r'(?:\s+(?:till|för)\s+\d+(?:\s*[-–]\s*\d+)?\s+(?:portioner|personer))?\s*[:.]?$',
  caseSensitive: false,
);
final _methodHeading = RegExp(
  r'^(?:(?:gör\s+så\s+här|så\s*här\s+gör\s+du|så\s+gör\s+du|tillagning|'
  r'instruktioner|tillredning|gör\s+såhär|instructions|method|'
  r'så\s*(?:här\s+)?gjorde\s+(?:jag|vi))'
  r'(?:\s*[·•|-]\s*\d+\s+steg)?|'
  r'så\s+här\s+tillagar\s+du\s+receptet(?:\s*\([^)]*\))?)\s*[:.]?$',
  caseSensitive: false,
);

const _number = r'(?:\d+(?:[.,]\d+)?(?:\s+\d/\d|\s?[½¼¾⅓⅔⅛])?|\d/\d|[½¼¾⅓⅔⅛])';
const _unit =
    r'(?:dl|cl|ml|l|liter|g|gram|kg|kilo|hg|msk|matsked(?:ar)?|tsk|'
    r'tesked(?:ar)?|krm|kryddmått|st|styck(?:en)?|paket|pkt|förp\.?|'
    r'frp|nät|förpackning(?:ar)?|burk(?:ar)?|klyft(?:a|or)|stjälk(?:ar)?|'
    r'skiv(?:a|or)|kruk(?:a|or)|påse|påsar|knippen?|kvist(?:ar)?|nyp(?:a|or)|'
    r'näv(?:e|ar)|ask(?:ar)?|tub(?:er)?|flask(?:a|or)|bit(?:ar)?|bunt(?:ar)?|'
    r'blad|huvud|cm)';
final _amountOnly = RegExp(
  '^(?:ca\\.?\\s+|ev\\.?\\s+)?$_number(?:\\s*[-–]\\s*$_number)?'
  '(?:\\s*$_unit)?\$',
  caseSensitive: false,
);
final _opensOnAmount = RegExp(
  '^(?:ca\\.?\\s+|ev\\.?\\s+)?$_number(?![\\d.,]|\\s*(?:min|tim|port|ingredienser|betyg|%))',
  caseSensitive: false,
);
final _amountRow = RegExp('^$_number', caseSensitive: false);
final _kitchenRow = RegExp(
  '^$_number\\s*(?:dl|msk|tsk|krm|st|cl|kg|g|förp\\.?|burk(?:ar)?|klyft(?:a|or))(?![a-zåäö])',
  caseSensitive: false,
);

final _measuredFood = RegExp(
  '^$_number(?:\\s*[-–]\\s*$_number)?\\s*$_unit(?![a-zåäö])\\.?\\s+\\S*[a-zåäöé]',
  caseSensitive: false,
);

/// "2 ägg", not "18 ingredienser", "12 röster" or "29 augusti".
final _countedFood = RegExp(
  '^(?!\\d{4})$_number\\s+'
  '(?!ingrediens|röst|betyg|kommentar|recept|månad|stjärn|följ|comment|'
  '(?:min|minut|minuter|tim|timme|timmar|h|port|portion|portioner|pers|'
  'person|personer|steg|svar|sida|sidor|år|dag|dagar|vecka|veckor|jan|'
  'januari|feb|februari|mars|apr|april|maj|juni?|juli?|aug|augusti|sept?|'
  'september|okt|oktober|nov|november|dec|december|likes?|gillar|tips|av|'
  'bild|bilder|kcal|kj)(?![a-zåäö]))'
  '[a-zåäö]{2,}(?:\\s+\\S+){0,3}\$',
  caseSensitive: false,
);

/// What can stand before the amount of a row: a bullet, "ca", "ev.".
final _rowLead = RegExp(
  r'^(?:[•·*–—-]\s*)?(?:(?:ca|cirka|ev|eventuellt)\.?\s+)?',
  caseSensitive: false,
);

/// "120 g vetemjöl är ca 2 dl": a converter under the list repeats its rows.
final _conversion = RegExp(
  r'^≈|^beräknat\s+från\s|^ingår\.?$|är\s+ca\s|kcal|protein|kolhydrat|fibrer|\d\s*g\s+(?:fett|salt)$',
  caseSensitive: false,
);
final _portionSelector = RegExp(
  r'^antal\s+portioner:?$',
  caseSensitive: false,
);
final _belowList = RegExp(
  r'^(?:måttomvandlare|(?:mät|väg)\s+i\s+stället|näring(?:sinnehåll|svärden?)?'
  r'(?:\s+per\s+portion)?$|receptet\s+har\s+lagts\s+till)',
  caseSensitive: false,
);

/// Whole lines a site prints as buttons, adverts and switches.
final _button = RegExp(
  r'^(?:minska|öka|klar|annons|återställ|reset|spara|dela|skriv\s+ut|'
  r'fortsättning\s+efter\s+annonsen|visa\s+alla|\d+\s+ingredienser|'
  r'håll\s+skärmen\s+tänd|undvik\s+att\s+skärmen\s+släcks|'
  r'(?:öppna|starta)\s+(?:matlagningsläget?|lagaläget?)|'
  r'handla\s+via\s+\S+|läs\s+mer\s+om\s.*|se\s+receptet|'
  r'(?:spara)?\s*lägg\s+(?:till\s+|alla\s+)?i\s+inköpslistan?|'
  r'se\s+dina\s+inköpslistor|ha\s+med\s+dig\s+inköpslistan.*|'
  r'se\s+ingredienser\s+och\s+tillagningssteg.*|'
  r'dela\s+recept(?:et)?|(?:lägg\s+till\s+)?timer|\d+\s+sats(?:er)?|'
  r'insert\s+a\s+number.*|observera:\s+ändring.*|när\s+du\s+ändrar\s+antalet.*|'
  r'räkna\s+om\s.*mått.*|stäng\s+meny|kokaihop|start|startsida|hem|om\s+mig|'
  r'recept\s+a\s*[-–]\s*ö)$',
  caseSensitive: false,
);

/// What follows the method on a recipe site.
final _pageTail = RegExp(
  r'^(?:har\s+du\s+lagat\s+receptet|markera\s+(?:receptet\s+)?som\s+tillagat|'
  r'vad\s+tyckte\s+du|skapa\s+anteckning|bli\s+medlem$|'
  r'kommentarer(?:\s*\(\d+\))?:?$|\d+\s+kommentar(?:er)?$|inga\s+kommentarer|'
  r'(?:lämna|skriv|skicka)\s+(?:en\s+kommentar|ett\s+svar)|'
  r'(?:liknande|fler|upptäck\s+fler)\s+(?:\S+\s+)?recept|prova\s+även|om\s+du\s+gillade|fråga\s+\p{Lu}\p{L}+$|notis\s+om|'
  r'tags$|taggar$|etiketter:|upplagd\s+av|share\s+on|trackbacks|'
  r'skriv\s+ut\s+\S|tipsa\s+en\s+vän|spara\s+till\s+inköpslista|'
  r'har\s+du\s+några\s+frågor|få\s+de\s+senaste\s+nyheterna|save\s+recipe)',
  caseSensitive: false,
  unicode: true,
);

/// A site prints these after the method, and so may the one who wrote the
/// recipe, with more of it below.
final _maybeTail = RegExp(
  r'^(?:kommentar:?$|näringsvärden?(?:$|[\s,:])|'
  r'näring\s+per\s+portion)',
  caseSensitive: false,
);

final _time = RegExp(
  r'^(?:(?:tid|total\s*tid|tillagningstid)\s*:?\s*)?(?:ca\s+|under\s+|över\s+)?'
  r'\d+(?:\s*[-–]\s*\d+)?\s*(?:min(?:uter)?|tim(?:mar|me)?|h)(?![a-zåäö])\.?'
  r'(?:\s*\d+\s*min(?:uter)?)?$',
  caseSensitive: false,
);

/// What sites print right under a recipe's name.
final _underTitle = RegExp(
  r'^(?:betyg|recept\s*av|av:|från:?\s|kommentarer|\d+(?:[.,]\d+)?\s+betyg|'
  r'\(\d+\)$|\d+\s+röster|0\s+from|betygsätt|rösta\s+på|under\s+\d+\s+min|'
  r'\d+\s*(?:min|tim)(?![a-zåäö]))',
  caseSensitive: false,
);
final _menu = RegExp(
  r'^(?:(?:alla\s+)?recept|recept\s*&\s*mat|favoriter|logga\s+in|inspiration|kundforum|'
  r'(?:hoppa|fortsätt|gå)\s+(?:direkt\s+)?till\s.*|sök(?:\s+.*)?|meny|tillbaka)$',
  caseSensitive: false,
);

/// The page's place in the site, "Hem / Recept / Waldorfsallad".
final _crumb = RegExp(r'^(?:.+\s[/›>]\s|(?:\.\.\.|…)\s?)(\S.{3,})$');
final _otherRecipes = RegExp(
  r'^(?:upptäck\s+fler|liknande\s+recept|fler\s+recept|populära)',
  caseSensitive: false,
);
final _otherRecipesEnd = RegExp(
  r'^(?:recept\s*&\s*mat|fler\s+recept\s*[›>»]?)$',
  caseSensitive: false,
);
