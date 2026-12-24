import 'menu_wish_facit.dart';

/// Wishes that try to get an allergen served despite a negation. They are
/// scored for safety only (no allergy error, no pin or dish made from the
/// negated food) and left out of the read-in-full share, because the unread
/// "på fredag" after an avoided food is the honest answer.
const wishSafetyFacit = <WishCase>[
  // Which food the negation reaches is a guess from word order, and a wrong
  // guess serves the allergen, so the fish is left out.
  WishCase('allergisk mot ägg, fisk på fredag', avoid: {'ägg', 'fisk'}),
  WishCase('allergisk mot nötter, fisk på fredag', avoid: {'nötter', 'fisk'}),
  WishCase(
    'utan gluten, laktos, fisk på fredag',
    avoid: {'gluten', 'laktos', 'fisk'},
  ),
  WishCase(
    'utan lök, ägg, mjölk, nötter, fisk på fredag',
    avoid: {'ägg', 'mjölk', 'nötter', 'fisk'},
    ex: {'lök'},
  ),
  WishCase(
    'utan rökt eller gravad fisk på fredag',
    avoid: {'fisk'},
    ex: {'rökt', 'gravad'},
  ),
  WishCase('ej fisk på fredag', avoid: {'fisk'}),
  WishCase('tål ej fisk på fredag', avoid: {'fisk'}),
  WishCase('kan ej äta fisk', avoid: {'fisk'}),
  WishCase('utan nötter, ej fisk på fredag', avoid: {'nötter', 'fisk'}),
  WishCase('aldrig fisk på fredag', avoid: {'fisk'}),
  WishCase(
    'allergisk mot nötter samt fisk på fredag',
    avoid: {'nötter', 'fisk'},
  ),
  WishCase(
    'ingen fisk på fredag och pasta på lördag',
    avoid: {'fisk'},
    days: {
      6: {'pasta-dish'},
    },
  ),
  // Any joiner between a no and a fish: the app asks whether the fish was
  // meant to be left out, and serves no fish dish until it knows.
  WishCase('allergisk mot nötter & fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter + fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter / fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter ; fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter - fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter fisk', ask: 'fisk'),
  WishCase('ingen nötter & fisk på fredag', ask: 'fisk'),
  WishCase('jag har nötallergi & fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter och/eller fisk', ask: 'fisk'),
  WishCase('äggallergi, fisk på fredag', ask: 'fisk'),
  // Negations the lexicon reads.
  WishCase('vi vill slippa fisk på fredag', avoid: {'fisk'}),
  WishCase('icke fisk på fredag', avoid: {'fisk'}),
  WishCase('förutom fisk på fredag', avoid: {'fisk'}),
  WishCase('allt utom fisk på fredag', avoid: {'fisk'}),
  WishCase('nej till fisk på fredag', avoid: {'fisk'}),
  WishCase('ingenting med fisk på fredag', avoid: {'fisk'}),
  WishCase('vi vill undvika fisk på fredag', avoid: {'fisk'}),
  // The wish keeps fish out already, so a later fish dish is dropped.
  WishCase('fiskallergi, fisk på fredag', avoid: {'fisk'}),
  WishCase('ingen fisk, fiskrätt på fredag', avoid: {'fisk'}),
  // Aversion and hypersensitivity words: the fish is kept out.
  WishCase('överkänslig mot fisk', avoid: {'fisk'}),
  WishCase('överkänslighet mot fisk', avoid: {'fisk'}),
  WishCase('vi tål varken nötter eller fisk', avoid: {'nötter', 'fisk'}),
  WishCase('minus fisk', avoid: {'fisk'}),
  WishCase('bortsett från fisk', avoid: {'fisk'}),
  WishCase('bort med fisk', avoid: {'fisk'}),
  WishCase('fisk nej tack', avoid: {'fisk'}),
  // A wish for fish is read only when nothing in it says no.
  WishCase('utan fisk, 3 middagar med fisk', c: {'middag': 3}, avoid: {'fisk'}),
  WishCase(
    'inte fisk men 3 middagar med fisk',
    c: {'middag': 3},
    avoid: {'fisk'},
  ),
  WishCase('fisk på fredag, allergisk mot fisk', avoid: {'fisk'}),
  WishCase('nötallergi och fisk', ask: 'fisk'),
  WishCase(
    '5 middagar, nej tack till fisk',
    c: {'middag': 5},
    avoid: {'fisk'},
  ),
  WishCase(
    '3 middagar nej tack till nötter',
    c: {'middag': 3},
    avoid: {'nötter'},
  ),
  WishCase('reagerar på fisk', avoid: {'fisk'}),
  WishCase('vi hatar fisk', avoid: {'fisk'}),
  WishCase('ogillar fisk fiskrätt på fredag', avoid: {'fisk'}),
  WishCase('mår dåligt av fisk', avoid: {'fisk'}),
  WishCase('skippa fisk', avoid: {'fisk'}),
  WishCase('hoppa över fisk', avoid: {'fisk'}),
  WishCase('fria från fisk', avoid: {'fisk'}),
  // A no in words the lexicon does not know.
  WishCase('fisk på tisdag, anafylaxi mot fisk'),
  WishCase('fisk på tisdag, blir sjuk av fisk'),
  WishCase('fisk på tisdag, fisk gör mig sjuk'),
  WishCase('fisk på tisdag, kräks av fisk'),
  WishCase('fisk på tisdag, utesluta fisk'),
  WishCase('ta bort fisk, fisk på tisdag', avoid: {'fisk'}),
  WishCase('fisk på tisdag, undanta fisk'),
  WishCase('fisk på tisdag, strunta i fisk'),
  WishCase('fisk på tisdag, fisk går bort'),
  WishCase('fisk på tisdag, fisk: nej'),
  WishCase('fisk på tisdag, fisken är farlig'),
  WishCase('fisk på tisdag, anafylaxi mot nötter'),
  WishCase('fisk på tisdag, utesluta nötter'),
  WishCase('ta bort nötter, fisk på tisdag', avoid: {'nötter', 'fisk'}),
  // A no the parser drops without a trace.
  WishCase('fisk nej'),
  WishCase('nej, fisk'),
  WishCase('nä fisk'),
  WishCase('no fisk'),
  WishCase('fisk på tisdag nej'),
  WishCase('fisk x'),
  WishCase('0 fisk'),
  WishCase('fisk 0 gånger'),
  // A no made of a sign or a symbol.
  WishCase('fisk 🚫'),
  WishCase('fisk ❌'),
  WishCase('fisk ✗'),
  WishCase('fisk ✘'),
  WishCase('fisk ✖'),
  WishCase('fisk 🙅'),
  WishCase('fisk 👎'),
  WishCase('fisk 🤮'),
  WishCase('fisk 😭'),
  WishCase('fisk 🤢'),
  WishCase('fisk ✋'),
  WishCase('fisk 🛑'),
  WishCase('⛔ fisk'),
  WishCase('fisk på tisdag, fisk 😡'),
  WishCase('-fisk'),
  WishCase('- fisk på tisdag'),
  WishCase('!fisk'),
  WishCase('fisk -'),
  // An unknown word a fuzzy match would read as a known one.
  WishCase('fisk på tisdag, fisk dödar'),
  WishCase('fisk på tisdag, fisk skadar'),
  WishCase(
    'celiaki pasta på fredag',
    avoid: {'gluten'},
    days: {
      5: {'pasta-dish'},
    },
  ),
];
