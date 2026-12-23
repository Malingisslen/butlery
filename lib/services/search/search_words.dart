/// Another name for the same food or dish, to look for as well.
const searchAliases = <String, String>{
  'chicken': 'kyckling',
  'kyckel': 'kyckling',
  'kycklingbröst': 'kycklingfilé',
  'salmon': 'lax',
  'gambas': 'räk',
  'shrimp': 'räk',
  'shrimps': 'räk',
  'prawn': 'räk',
  'prawns': 'räk',
  'scampi': 'räk',
  'räkor': 'scampi',
  'räka': 'scampi',
  'räkorna': 'scampi',
  'sill': 'strömming',
  'sillen': 'strömming',
  'cod': 'torsk',
  'tuna': 'tonfisk',
  'egg': 'ägg',
  'tomato': 'tomat',
  'tomatoes': 'tomat',
  'onion': 'lök',
  'garlic': 'vitlök',
  'lentils': 'lins',
  'chickpeas': 'kikärt',
  'spinach': 'spenat',
  'carrot': 'morot',
  'carrots': 'morot',
  'morötter': 'morot',
  'morot': 'morötter',
  'corn': 'majs',
  'apple': 'äpple',
  'apples': 'äpple',
  'lemon': 'citron',
  'butter': 'smör',
  'cream': 'grädde',
  'milk': 'mjölk',
  'bacon': 'sidfläsk',
  'ham': 'skinka',
  'turkey': 'kalkon',
  'zucchini': 'squash',
  'squash': 'zucchini',
  'aubergine': 'äggplanta',
  'äggplanta': 'aubergine',
  'sötpotatis': 'batat',
  'jordärtskocka': 'jordärtskock',
  'avocado': 'avokado',
  'koriander': 'cilantro',
  'färsk potatis': 'färskpotatis',
  'purjo': 'purjolök',
  'schampinjoner': 'champinjon',
  'halloumi': 'grillost',
  'grillost': 'halloumi',
  'bolognese': 'köttfärssås',
  'bolognaise': 'köttfärssås',
  'köttfärssås': 'bolognese',
  'köttfärs': 'nötfärs|blandfärs|lammfärs|fläskfärs|högrevsfärs',
  'broiler': 'kyckling',
  'kyklig': 'kyckling',
  'kykling': 'kyckling',
  'pyttipanna': 'pytt i panna',
  'raggmunk': 'rårak',
  'rårakor': 'raggmunk',
  'ärter': 'ärt',
  'kyckis': 'kyckling',
  'höns': 'kyckling',
  'höna': 'kyckling',
  'hönan': 'kyckling',
  'spagge': 'spaghetti',
  'färskost': 'philadelphia',
  'coconut': 'kokos',
  'cucumber': 'gurka',
  'pepper': 'paprika',
  'pear': 'päron',
  'strawberry': 'jordgubb',
  'strawberries': 'jordgubb',
  'blueberries': 'blåbär',
  'raspberries': 'hallon',
  'cinnamon': 'kanel',
  'ginger': 'ingefära',
  'oats': 'havre',
  'flour': 'mjöl',
  'cauliflower': 'blomkål',
  'peas': 'ärt',
  'veal': 'kalv',
  'duck': 'anka',
  'peanut': 'jordnöt',
  'peanuts': 'jordnöt',
  'nut': 'nötter',
  'nuts': 'nötter',
  'almond': 'mandel',
  'almonds': 'mandel',
  'walnut': 'valnöt',
  'walnuts': 'valnöt',
  'hazelnut': 'hasselnöt',
  'hazelnuts': 'hasselnöt',
  'pecan': 'pekannöt',
  'pistachio': 'pistage',
  'cashews': 'cashew',
  'soy': 'soja',
  'soya': 'soja',
  'wheat': 'vete',
  'sesame': 'sesam',
  'mustard': 'senap',
  'celery': 'selleri',
  'shellfish': 'skaldjur',
  'lobster': 'hummer',
  'crab': 'krabba',
  'mussel': 'mussl',
  'mussels': 'mussl',
  'cheese': 'ost',
  'fish': 'fisk',
  'nötfärs': 'köttfärs',
  'blandfärs': 'köttfärs',

  'mos': 'potatismos',
  'fetaost': 'feta',
  'kikärtor': 'kikärt',
  'havregryn': 'havre',
  'yoghurt': 'yogurt',
  'chorizo': 'korv',
};

/// Words that say nothing about which recipe is meant: what a sentence is
/// built of, and what every recipe is.
const searchFillers =
    'jag du han hon vi ni de dom man mig dig oss er dem sig min mitt mina din '
    'ditt dina vår vårt våra ert era sin sitt sina en ett den det de detta denna '
    'dessa dom här där som och samt eller men för att så om än ju nog väl '
    'bara också även ens typ liksom kanske gärna helst hellre något nåt nått '
    'nånting någonting någon nån några nåra all allt alla lite litet mer mest '
    'mycket ganska rätt väldigt jätte super riktigt extra vad vilken vilket '
    'vilka vem hur när var varför kan kunde ska skulle vill ville får fick '
    'måste bör är var vara varit blir bli blev har hade ha haft gör göra gjort '
    'gjorde ger ge finns finnas går gå kommer komma tar ta tag tänkte tänkt '
    'behöver vet tror hitta hittar visa ser se leta letar söker sök sökt '
    'laga lagar lagat lagad tillaga äta äter käkar servera bjud bjuder '
    'göra föreslå förslag tips tipsa ide idé idéer ideer inspiration recept '
    'receptet recepten mat maten maträtt maträtter rätt rätter rätten krubb käk '
    'käket middagsförslag måltid måltider i på av till från med hos vid under '
    'över åt ur mot efter före innan bland per utöver ikväll kväll kvällen '
    'idag imorgon imorn dag dagen natt vecka veckan gott god goda gode godaste '
    'bra fin fint fina bäst skön snygg smarrig smarrigt smaskig smaskigt '
    'mumsig mumsigt yummy tack snälla please hej hallå ja nej okej ok hm eh öh '
    'rolig roligt roliga trevlig trevligt passande passar lämplig lämpligt '
    'sugen suget hungrig känner känns verkar känna funkar fungerar använda '
    'använder användas hemma hemmet kylen kylskåpet skafferiet rester resten '
    'kvar slut slänga blev över innehåller innehålla baserat baserad '
    'bas slags sorts sort typen stil stilen aktig aktigt liknande '
    'personer person pers portioner portion port st stycken styck '
    'min minuter minut timme timmar tim h max högst minst inom ungefär cirka ca '
    'runt drygt '
    'ingrediens ingredienser ingredienserna nu sen sedan snart igen alltid '
    'ibland annat annan andra annorlunda speciell speciellt särskilt '
    'gillar gilla gillas älskade massa mängd massor sjukt skit just precis '
    'liten litet stor stora sån sånt sådan sådant jaa jaha aha hmm öhm alltså '
    'liksom egentligen verkligen upp ner ut in fram köket jobb skola snäll snälla '
    'leta kolla kika samling samlingen samlingar kokbok kokboken boken mapp '
    'mappen vänlig vänligt vänliga tänkt planerar planera undrar undra fråga '
    'saker sak grej grejer grejor nån nåt nåra inget ingen oss barnens själv '
    'svälter ihjäl dör hungriga magen kurrar middagen passa saknar hjälp '
    'hjälpa vänligen står plus samma idéfattig förlåt ursäkta suck dags hitta burk burkar paket '
    'förpackning alternativ alternativen variant varianter riktig riktigt smaker '
    'smaka smakar läckerheter måltiden själva hela helt håller blivit dags '
    'kompis farsan morsan mannen frun sambon '
    'the a an with for and or to of in on i my me some something food recipe '
    'recipes dish dishes meal make cook what can want need is good nice';
