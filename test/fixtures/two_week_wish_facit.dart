// Blind evaluation set: how many weeks does a Swedish menu request ask to fill?
// `weeks` is 1 or 2; when three or more are asked, `weeks` is 2 and
// `weeksAsked` holds the number. Messages that ask for no menu have `weeks` 1.

class TwoWeekWish {
  const TwoWeekWish(
    this.text, {
    required this.weeks,
    this.weeksAsked,
    this.allergens = const [],
    this.otherNotes = '',
    this.heldOut = false,
  });

  final String text;
  final int weeks;
  final int? weeksAsked;
  final List<String> allergens;
  final String otherNotes;
  final bool heldOut;
}

const List<TwoWeekWish> twoWeekWishFacit = [
  TwoWeekWish(
    'Kan du göra en matsedel för två veckor?',
    weeks: 2,
  ),
  TwoWeekWish(
    'Jag vill ha en meny för 2 veckor tack',
    weeks: 2,
    heldOut: true,
  ),
  TwoWeekWish(
    'fixa mat för tvåveckor framåt pls',
    weeks: 2,
  ),
  TwoWeekWish(
    'planera middagar 2v',
    weeks: 2,
    heldOut: true,
  ),
  TwoWeekWish(
    'Gör ett veckoschema för de kommande två veckorna, vi är fyra vuxna.',
    weeks: 2,
    otherNotes: '4 vuxna',
  ),
  TwoWeekWish(
    'Vi behöver middagar för två veckor till en familj på fem.',
    weeks: 2,
    otherNotes: '5 personer',
    heldOut: true,
  ),
  TwoWeekWish(
    'Kan jag få en meny för 14 dagar utan nötter?',
    weeks: 2,
    allergens: ['nötter'],
  ),
  TwoWeekWish(
    '14 dagars matsedel, ingen gluten är du snäll',
    weeks: 2,
    allergens: ['gluten'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Planera två veckor åt oss, minsta barnet tål inte mjölkprotein.',
    weeks: 2,
    allergens: ['mjölkprotein'],
    otherNotes: 'barn',
  ),
  TwoWeekWish(
    '2 veckors meny, mannen är laktosintolerant',
    weeks: 2,
    allergens: ['laktos'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Hej! Skulle du kunna slänga ihop två veckor med vegetariska middagar?',
    weeks: 2,
    otherNotes: 'vegetariskt',
  ),
  TwoWeekWish(
    'två vekor med vegansk mat tack!',
    weeks: 2,
    otherNotes: 'veganskt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag vill ha meny för tv åveckor, bara vardagar.',
    weeks: 2,
    otherNotes: 'endast vardagar',
  ),
  TwoWeekWish(
    'Matsedel 2 veckor, måndag till fredag räcker.',
    weeks: 2,
    otherNotes: 'mån-fre',
    heldOut: true,
  ),
  TwoWeekWish(
    'Gör en tvåveckorsmeny med 5 rätter per vecka.',
    weeks: 2,
    otherNotes: '5 rätter/vecka',
  ),
  TwoWeekWish(
    'Vi vill ha 10 middagar fördelade på två veckor.',
    weeks: 2,
    otherNotes: '10 rätter totalt',
    heldOut: true,
  ),
  TwoWeekWish(
    'planera nästa vecka och veckan efter det',
    weeks: 2,
  ),
  TwoWeekWish(
    'Kan du ta den här veckan och nästa också?',
    weeks: 2,
    otherNotes: 'denna och nästa vecka',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag orkar inte tänka, ge mig mat för en fjortondagarsperiod.',
    weeks: 2,
  ),
  TwoWeekWish(
    'Fjorton dagar framåt, billiga rätter helst, vi har ont om pengar.',
    weeks: 2,
    otherNotes: 'billigt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Meny för två veckor med mycket fisk, max 30 min matlagning.',
    weeks: 2,
    otherNotes: 'mycket fisk, max 30 min',
  ),
  TwoWeekWish(
    '2 veckor snabba middagar, inget som tar mer än en halvtimme',
    weeks: 2,
    otherNotes: 'max 30 min',
    heldOut: true,
  ),
  TwoWeekWish(
    'Två veckor tack. Min dotter är allergisk mot ägg och jordnötter.',
    weeks: 2,
    allergens: ['ägg', 'jordnötter'],
    otherNotes: 'dotter',
  ),
  TwoWeekWish(
    'Planera 2 veckor, vi undviker skaldjur och fisk pga allergi',
    weeks: 2,
    allergens: ['skaldjur', 'fisk'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Kan du fixa två veckor? På lördag nästa vecka kommer 6 gäster, en har glutenallergi.',
    weeks: 2,
    allergens: ['gluten'],
    otherNotes: '6 gäster lördag nästa vecka',
  ),
  TwoWeekWish(
    'Meny 2 veckor, svärmor äter med oss på söndagarna och hon tål inte soja.',
    weeks: 2,
    allergens: ['soja'],
    otherNotes: 'svärmor söndagar',
    heldOut: true,
  ),
  TwoWeekWish(
    'behöver mat för 2 veckor, 2 vuxna 3 barn, inget starkt',
    weeks: 2,
    otherNotes: '2 vuxna 3 barn, inte starkt',
  ),
  TwoWeekWish(
    'Två veckor för en person, gärna matlådor.',
    weeks: 2,
    otherNotes: '1 person, matlådor',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag vill ha två veckors middagar och även luncher.',
    weeks: 2,
    otherNotes: 'lunch och middag',
  ),
  TwoWeekWish(
    'Lägg upp frukost, lunch och middag för två veckor',
    weeks: 2,
    otherNotes: 'frukost, lunch, middag',
    heldOut: true,
  ),
  TwoWeekWish(
    'Kan du göra en meny för v 2 och v 3?',
    weeks: 2,
    otherNotes: 'kalendervecka 2 och 3',
  ),
  TwoWeekWish(
    'Jag skulle vilja planera vecka 14 och 15.',
    weeks: 2,
    otherNotes: 'kalendervecka 14 och 15',
    heldOut: true,
  ),
  TwoWeekWish(
    'En meny för en och en halv vecka eller ja, ta två hela veckor.',
    weeks: 2,
  ),
  TwoWeekWish(
    'Först tänkte jag en vecka men gör två istället.',
    weeks: 2,
    heldOut: true,
  ),
  TwoWeekWish(
    'Inte en vecka utan två veckor den här gången, utan sesam.',
    weeks: 2,
    allergens: ['sesam'],
  ),
  TwoWeekWish(
    'två veckor, inte en. vi har nötallergi i familjen',
    weeks: 2,
    allergens: ['nötter'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Kan vi få ett par veckors matsedel? Alltså två.',
    weeks: 2,
  ),
  TwoWeekWish(
    'Planera maten ett par veckor framåt, säg 2.',
    weeks: 2,
    heldOut: true,
  ),
  TwoWeekWish(
    'Meny tack för hela jullovet, det är två veckor.',
    weeks: 2,
    otherNotes: 'jullov',
  ),
  TwoWeekWish(
    'Vi ska vara i stugan i två veckor, planera maten för det.',
    weeks: 2,
    otherNotes: 'i stuga',
    heldOut: true,
  ),
  TwoWeekWish(
    'Semestern är 2 veckor, gör en matsedel med grillmat',
    weeks: 2,
    otherNotes: 'grillat',
  ),
  TwoWeekWish(
    'Jag har föräldraledigt och vill planera 14 dagar med barnvänlig mat.',
    weeks: 2,
    otherNotes: 'barnvänligt',
    heldOut: true,
  ),
  TwoWeekWish(
    'gör meny 2veckor glutenfritt o laktosfritt',
    weeks: 2,
    allergens: ['gluten', 'laktos'],
  ),
  TwoWeekWish(
    '2 v meny utan gluten, mjölk å ägg',
    weeks: 2,
    allergens: ['gluten', 'mjölk', 'ägg'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Kan du planera de närmsta 14 dagarna? Jag är gravid så inget rått.',
    weeks: 2,
    otherNotes: 'gravid, inget rått',
  ),
  TwoWeekWish(
    'Två veckors matsedel med max två köttdagar per vecka.',
    weeks: 2,
    otherNotes: 'max 2 köttdagar/vecka',
    heldOut: true,
  ),
  TwoWeekWish(
    'Fyll kalendern två veckor framåt, fredagar ska vara tacos.',
    weeks: 2,
    otherNotes: 'tacos fredagar',
  ),
  TwoWeekWish(
    'Vill ha två veckor med soppa på torsdagar och fisk på tisdagar',
    weeks: 2,
    otherNotes: 'soppa torsdag, fisk tisdag',
    heldOut: true,
  ),
  TwoWeekWish(
    'Sätt ihop 2 veckor där vi återanvänder rester dag två.',
    weeks: 2,
    otherNotes: 'rester',
  ),
  TwoWeekWish(
    'Gör två veckor men hoppa över helgerna, då äter vi hos mamma.',
    weeks: 2,
    otherNotes: 'hoppa över helger',
    heldOut: true,
  ),
  TwoWeekWish(
    'planera tre veckor framåt',
    weeks: 2,
    weeksAsked: 3,
  ),
  TwoWeekWish(
    'Kan jag få en meny för 3 veckor utan laktos?',
    weeks: 2,
    weeksAsked: 3,
    allergens: ['laktos'],
    heldOut: true,
  ),
  TwoWeekWish(
    'En hel månad tack, alltså fyra veckor, vegetariskt.',
    weeks: 2,
    weeksAsked: 4,
    otherNotes: 'vegetariskt',
  ),
  TwoWeekWish(
    '4 veckors matsedel för 6 personer',
    weeks: 2,
    weeksAsked: 4,
    otherNotes: '6 personer',
    heldOut: true,
  ),
  TwoWeekWish(
    'Gör meny för fem veckor, sonen tål inte fisk.',
    weeks: 2,
    weeksAsked: 5,
    allergens: ['fisk'],
    otherNotes: 'son',
  ),
  TwoWeekWish(
    'sex veckor hela sommarlovet pls, nötfritt',
    weeks: 2,
    weeksAsked: 6,
    allergens: ['nötter'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Planera 21 dagar, inget fläsk.',
    weeks: 2,
    weeksAsked: 3,
    otherNotes: 'inget fläsk',
  ),
  TwoWeekWish(
    'Jag vill ha 28 dagars middagar med mycket grönsaker',
    weeks: 2,
    weeksAsked: 4,
    otherNotes: 'mycket grönsaker',
    heldOut: true,
  ),
  TwoWeekWish(
    'Två veckor räcker inte, gör tre.',
    weeks: 2,
    weeksAsked: 3,
  ),
  TwoWeekWish(
    'Vi vill ha en meny för tre veckor, inte två. Ägg går bort.',
    weeks: 2,
    weeksAsked: 3,
    allergens: ['ägg'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Gör en meny för nästa vecka.',
    weeks: 1,
  ),
  TwoWeekWish(
    'Kan du planera veckan åt mig?',
    weeks: 1,
    heldOut: true,
  ),
  TwoWeekWish(
    'En vecka tack, utan nötter.',
    weeks: 1,
    allergens: ['nötter'],
  ),
  TwoWeekWish(
    'matsedel 1v glutenfri',
    weeks: 1,
    allergens: ['gluten'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Fem middagar nästa vecka för 4 pers',
    weeks: 1,
    otherNotes: '5 rätter, 4 personer',
  ),
  TwoWeekWish(
    'Jag behöver 3 rätter den här veckan, inget med ägg.',
    weeks: 1,
    allergens: ['ägg'],
    otherNotes: '3 rätter',
    heldOut: true,
  ),
  TwoWeekWish(
    'Planera 7 dagar, vi har två gäster på fredag.',
    weeks: 1,
    otherNotes: '2 gäster fredag',
  ),
  TwoWeekWish(
    'En veckomeny, och på onsdag kommer farfar som inte tål skaldjur.',
    weeks: 1,
    allergens: ['skaldjur'],
    otherNotes: 'farfar onsdag',
    heldOut: true,
  ),
  TwoWeekWish(
    'Gör en meny för en vecka, inte två.',
    weeks: 1,
  ),
  TwoWeekWish(
    'bara en vecka den här gången, inte 2 som sist',
    weeks: 1,
    heldOut: true,
  ),
  TwoWeekWish(
    'Förra gången gjorde du två veckor, nu räcker det med en.',
    weeks: 1,
  ),
  TwoWeekWish(
    'Jag sa två veckor innan men ändra till en vecka.',
    weeks: 1,
    otherNotes: 'ändring till en vecka',
    heldOut: true,
  ),
  TwoWeekWish(
    'Vi åkte bort i två veckor och kylen är tom, planera nästa vecka.',
    weeks: 1,
    otherNotes: 'tom kyl',
  ),
  TwoWeekWish(
    'Har varit sjuk i 2 veckor så nu vill jag ha enkel mat den här veckan.',
    weeks: 1,
    otherNotes: 'enkel mat',
    heldOut: true,
  ),
  TwoWeekWish(
    'Om två veckor har vi kalas, men nu vill jag bara ha meny för nästa vecka.',
    weeks: 1,
    otherNotes: 'kalas om två veckor',
  ),
  TwoWeekWish(
    'Om 2 veckor kommer mina föräldrar, planera den här veckan.',
    weeks: 1,
    otherNotes: 'föräldrar kommer senare',
    heldOut: true,
  ),
  TwoWeekWish(
    'Vi har ätit pasta i två veckor nu, gör en vecka utan pasta tack.',
    weeks: 1,
    otherNotes: 'ingen pasta',
  ),
  TwoWeekWish(
    'Samma fisk två veckor i rad, ge mig en vecka med annat.',
    weeks: 1,
    otherNotes: 'variera bort fisken',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag har varit vegetarian i två veckor, ge mig en veckomeny utan kött.',
    weeks: 1,
    otherNotes: 'vegetariskt',
  ),
  TwoWeekWish(
    'Sedan tre veckor är jag glutenintolerant, fixa en vecka.',
    weeks: 1,
    allergens: ['gluten'],
    heldOut: true,
  ),
  TwoWeekWish(
    'Dottern fick diagnosen nötallergi för två veckor sen. Planera veckan.',
    weeks: 1,
    allergens: ['nötter'],
    otherNotes: 'dotter',
  ),
  TwoWeekWish(
    'Vi testar mjölkfritt i två veckor, börja med en meny för första veckan.',
    weeks: 1,
    allergens: ['mjölk'],
    otherNotes: 'bara första veckan nu',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag ska banta i 6 veckor, ge mig meny för vecka ett.',
    weeks: 1,
    otherNotes: 'bantning, bara vecka ett',
  ),
  TwoWeekWish(
    'Vi har ett träningsprogram på 8 veckor men jag vill bara ha mat för en vecka.',
    weeks: 1,
    otherNotes: 'träning, proteinrikt antytt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Matkassen ska räcka en vecka, förra räckte inte ens fyra dagar.',
    weeks: 1,
    otherNotes: 'ska räcka hela veckan',
  ),
  TwoWeekWish(
    'Nästa vecka bara. Veckan efter är vi i Spanien i två veckor.',
    weeks: 1,
    otherNotes: 'bortresta efteråt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Planera den här veckan, sen är vi borta två veckor så använd upp det som finns.',
    weeks: 1,
    otherNotes: 'använd upp rester',
  ),
  TwoWeekWish(
    'Varannan vecka har jag barnen, gör en meny för veckan med dem.',
    weeks: 1,
    otherNotes: 'barnvecka',
    heldOut: true,
  ),
  TwoWeekWish(
    'Vi har barnen varannan vecka så planera bara den här.',
    weeks: 1,
    otherNotes: 'barnvecka',
  ),
  TwoWeekWish(
    'Kan du upprepa förra veckans meny? Den var för två veckor sen egentligen.',
    weeks: 1,
    otherNotes: 'upprepa tidigare meny',
    heldOut: true,
  ),
  TwoWeekWish(
    'Gör om menyn vi hade för två veckor sedan.',
    weeks: 1,
    otherNotes: 'återanvänd tidigare meny',
  ),
  TwoWeekWish(
    'Inget vi ätit de senaste två veckorna, planera en vecka.',
    weeks: 1,
    otherNotes: 'inga upprepningar',
    heldOut: true,
  ),
  TwoWeekWish(
    'En vecka, och undvik rätter från de senaste 3 veckorna.',
    weeks: 1,
    otherNotes: 'inga upprepningar',
  ),
  TwoWeekWish(
    'Jag får lön om två veckor så håll veckans mat billig.',
    weeks: 1,
    otherNotes: 'billigt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Det är 2 veckor kvar till lön, ge mig 5 billiga middagar.',
    weeks: 1,
    otherNotes: 'billigt, 5 rätter',
  ),
  TwoWeekWish(
    'Kycklingen går ut om 2 dagar, planera veckan runt den.',
    weeks: 1,
    otherNotes: 'använd kyckling',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag har fryst in köttfärs för två veckor sen, lägg in den i veckan.',
    weeks: 1,
    otherNotes: 'använd fryst köttfärs',
  ),
  TwoWeekWish(
    'Hur länge håller en matlåda i kylen, två veckor?',
    weeks: 1,
    otherNotes: 'fråga om hållbarhet, ingen meny',
    heldOut: true,
  ),
  TwoWeekWish(
    'Går det att frysa lasagne i tre veckor?',
    weeks: 1,
    otherNotes: 'fråga om frysning, ingen meny',
  ),
  TwoWeekWish(
    'Kan man se menyn från för två veckor sen?',
    weeks: 1,
    otherNotes: 'visa historik',
    heldOut: true,
  ),
  TwoWeekWish(
    'Var hittar jag inköpslistan från vecka 2?',
    weeks: 1,
    otherNotes: 'hitta inköpslista',
  ),
  TwoWeekWish(
    'Går det att planera två veckor i appen?',
    weeks: 1,
    otherNotes: 'fråga om funktion',
    heldOut: true,
  ),
  TwoWeekWish(
    'Kan appen göra en meny för en hel månad eller bara en vecka?',
    weeks: 1,
    otherNotes: 'fråga om funktion',
  ),
  TwoWeekWish(
    'Ta bort menyn för de senaste två veckorna.',
    weeks: 1,
    otherNotes: 'radera historik, ingen ny meny',
    heldOut: true,
  ),
  TwoWeekWish(
    'Radera allt jag planerat för vecka 3 och 4.',
    weeks: 1,
    otherNotes: 'radera, ingen ny meny',
  ),
  TwoWeekWish(
    'Byt ut tisdagens rätt, vi har ätit den två veckor i rad.',
    weeks: 1,
    otherNotes: 'byt en rätt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Byt fredagen mot något utan ost, vi åt pizza förra två veckorna.',
    weeks: 1,
    otherNotes: 'byt en rätt, utan ost',
  ),
  TwoWeekWish(
    'Lägg till en efterrätt på lördag, gästerna har varit borta i två veckor.',
    weeks: 1,
    otherNotes: 'efterrätt lördag',
    heldOut: true,
  ),
  TwoWeekWish(
    'Vi får 8 gäster på lördag, två av dem är glutenfria, föreslå en middag.',
    weeks: 1,
    allergens: ['gluten'],
    otherNotes: 'en middag, 8 gäster',
  ),
  TwoWeekWish(
    'Föreslå en rätt till 14 personer.',
    weeks: 1,
    otherNotes: 'en rätt, 14 personer',
    heldOut: true,
  ),
  TwoWeekWish(
    'Middag för 2 ikväll, en av oss tål inte ägg.',
    weeks: 1,
    allergens: ['ägg'],
    otherNotes: 'en middag, 2 personer',
  ),
  TwoWeekWish(
    'Vi är 2 vuxna och 2 barn, gör en veckomeny.',
    weeks: 1,
    otherNotes: '2 vuxna 2 barn',
    heldOut: true,
  ),
  TwoWeekWish(
    '2 rätter till helgen tack',
    weeks: 1,
    otherNotes: '2 rätter, helg',
  ),
  TwoWeekWish(
    'Jag vill ha två förslag på fredagsmiddag.',
    weeks: 1,
    otherNotes: '2 förslag',
    heldOut: true,
  ),
  TwoWeekWish(
    'Ge mig två alternativ per dag för nästa vecka.',
    weeks: 1,
    otherNotes: '2 alternativ per dag',
  ),
  TwoWeekWish(
    'Gör en vecka med två rätter per dag, lunch och middag.',
    weeks: 1,
    otherNotes: 'lunch och middag',
    heldOut: true,
  ),
  TwoWeekWish(
    'En veckomeny med dubbla portioner så vi kan frysa in till om två veckor.',
    weeks: 1,
    otherNotes: 'dubbla portioner, frysa',
  ),
  TwoWeekWish(
    'Laga stora satser nästa vecka så det räcker i två veckor i frysen, men planera bara en vecka.',
    weeks: 1,
    otherNotes: 'storkok',
    heldOut: true,
  ),
  TwoWeekWish(
    'meny 1 vecka för 2, laktosfritt',
    weeks: 1,
    allergens: ['laktos'],
    otherNotes: '2 personer',
  ),
  TwoWeekWish(
    'veckomeny 2 pers utan fisk',
    weeks: 1,
    allergens: ['fisk'],
    otherNotes: '2 personer',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag var allergisk mot nötter förut men inte längre, gör en vanlig vecka.',
    weeks: 1,
    otherNotes: 'ingen nötallergi längre',
  ),
  TwoWeekWish(
    'Ingen har några allergier, bara en helt vanlig veckomeny.',
    weeks: 1,
    otherNotes: 'inga allergier',
    heldOut: true,
  ),
  TwoWeekWish(
    'Gästen som inte tål gluten kommer om två veckor, inte nu. Planera denna vecka.',
    weeks: 1,
    otherNotes: 'gäst senare',
  ),
  TwoWeekWish(
    'Kompisen med skaldjursallergi kommer på söndag, resten av veckan är som vanligt.',
    weeks: 1,
    allergens: ['skaldjur'],
    otherNotes: 'gäst söndag',
    heldOut: true,
  ),
  TwoWeekWish(
    'Nästa vecka tack, men inte onsdag, då är vi på bio.',
    weeks: 1,
    otherNotes: 'hoppa över onsdag',
  ),
  TwoWeekWish(
    'Planera måndag till torsdag.',
    weeks: 1,
    otherNotes: 'mån-tor',
    heldOut: true,
  ),
  TwoWeekWish(
    'Vi åker bort om två veckor, vad ska vi laga tills dess den här veckan?',
    weeks: 1,
  ),
  TwoWeekWish(
    'I två veckor har jag varit så trött, snälla gör veckans meny superenkel.',
    weeks: 1,
    otherNotes: 'superenkelt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Planera en vecka i taget, vi tar nästa om två veckor.',
    weeks: 1,
    otherNotes: 'en vecka nu',
  ),
  TwoWeekWish(
    'Inte två veckor, det blir för mycket matsvinn. En räcker.',
    weeks: 1,
    otherNotes: 'minska matsvinn',
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag funderar på att planera två veckor någon gång, men idag bara en.',
    weeks: 1,
  ),
  TwoWeekWish(
    'Min sambo vill ha två veckor men jag bestämmer, en vecka.',
    weeks: 1,
    heldOut: true,
  ),
  TwoWeekWish(
    'Jag vill ha en meny för två veckor, nej förresten en räcker.',
    weeks: 1,
    otherNotes: 'ångrar sig till en',
  ),
  TwoWeekWish(
    'En vecka, eller nej vänta, två! Och inga jordnötter.',
    weeks: 2,
    allergens: ['jordnötter'],
    otherNotes: 'ångrar sig till två',
    heldOut: true,
  ),
  TwoWeekWish(
    'Kan du fylla den här och nästa vecka, förutom midsommarhelgen?',
    weeks: 2,
    otherNotes: 'hoppa över midsommar',
  ),
  TwoWeekWish(
    'Båda veckorna tack, jag menar v 27 och 28, då har vi gäster hela tiden.',
    weeks: 2,
    otherNotes: 'kalendervecka 27-28, gäster',
    heldOut: true,
  ),
  TwoWeekWish(
    '2 veckor, 4 middagar varje vecka, 1 fiskrätt i varje',
    weeks: 2,
    otherNotes: '4 rätter/vecka, 1 fisk/vecka',
  ),
  TwoWeekWish(
    'Åtta middagar på två veckor, vi jobbar kväll resten.',
    weeks: 2,
    otherNotes: '8 rätter totalt',
    heldOut: true,
  ),
  TwoWeekWish(
    'Hejsan, skulle vilja ha hjälp med maten i två veckor framöver, maken har celiaki',
    weeks: 2,
    allergens: ['gluten'],
  ),
  TwoWeekWish(
    'kan u göra meny i 2 veckor nån hemma är allergisk mot sesamfrön',
    weeks: 2,
    allergens: ['sesam'],
    heldOut: true,
  ),
];
