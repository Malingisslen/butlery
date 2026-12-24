/// Swedish words one letter from the name of a food that are words of their
/// own, so [NameSlip] leaves them: "soppa" is not "coppa". Found by asking the
/// rule about a Swedish dictionary.

final Set<String> wordsNearFood =
    ('adel adlar almar amen andel anklar anlägg antal arma armen avans '
            'avar avel backe bandy banner bingar bjärta blodrika blot brass brodd '
            'broddar brunst bult burka bädda böja bölja böljor chick citriner '
            'clementin clementiner dalar damen damer diakon disk diska doppa '
            'dramen drulle dumpa dunkel dussin dussinen döding ekan fana fara '
            'faran farma fifflar finsprit fiska fiskas fjäder fjärding flask '
            'fläck fläk fora fris friska frost fruktos frulle fullo fäna färja '
            'förna gass gatten gjort glasar glasas goda grant grattis gunga gärda '
            'gärna hagel hagels hala hava helvete hundkex hönor hötter ikon inser '
            'iskorn jogurt julmyst kabel kabin kaja kalkar kalkonen kalls kamel '
            'kamelen kamin kandisocker kanon karg karva kasa kasen kasse kitsch '
            'klipper kliver klöste knack koja koks kola kombi komjölk koppa korar '
            'korgar krubba kulle kupper kura käck kändis köken lammen landis '
            'langa lass lasso lasta lien liken lindade linje lipa loken lumen '
            'luten läkar länga läste lätt lättar låga låna lånta låste låstång '
            'löjen löjor löse lösge magert magi makros malmar manin marsian '
            'maskors mata medvurst minimas modell modeller mosse motell muckat '
            'mule mummel munta munter musse märgen nagels nesan nummer nylon näck '
            'nötmjölk ocker ostbröd ostkorg oxen peso pinade pinne piraya plasta '
            'plaster platt plattar poeter prata presto puma pyntade pösa pöste '
            'raffinerat raken rammen rappa rasse rata reven rika ring ringa '
            'ringla risa rodd roddar rumla runga ruska ryska råkost rårs rötter '
            'sadlar salladsskål salva sans scilla sela sjöorre skenen skopa '
            'skopor skorv skov skrek skri skrin skriv skruvad skruvbar skylla '
            'skött slott släck smak sminka snäpper solos sopen soppa sovas spela '
            'spelat speta spruts stare steklar strils stripas stripps stryps stut '
            'sugare sulan surra svajs svartfot syran säck sållad tempa timman '
            'timme tinga tomt tomter tork tossa tovor trappa tratts trodd truts '
            'tränat tynga tändtråd tärna tätnat törnat unga vamp varg varna '
            'viktoria vildros vildvin vindor vingad värna yogi yogurt yran yster '
            'ärter ånga åring ökar öken örring öste')
        .split(' ')
        .toSet();

/// Aliases in the ingredient registry that are misspellings themselves. They
/// find the food, but nothing is corrected to them.
const misspelledNames = {
  'blodpuding', 'blommkål', 'brocoli', 'brocolli', 'canneloni', //
  'farna', 'fettucine', 'flaskfile', 'fläskfile', 'fläskkarre',
  'fläskytterfile', 'humus', 'högrrev', 'karre', 'korsbär', 'kycklingfile',
  'kycklingfileer', 'lammfile', 'leverpatté', 'limppa', 'lojrom',
  'mulbär', 'kaninköt', 'oxfile', 'parmezan', 'sjöföring', 'souvas',
  'spagetti', 'spet', 'surkal', 'tackjölk', 'tomatpure',
  'vattenkastanj', 'vildsvinsfars', 'viltköttt', 'xantan', 'ytterfile',
  'yttrefilé', 'fruktoyghurt', 'vattenkastajer', 'buljonben', 'libbsticka',
  'bärcompott', 'karljohansvamp', 'sillafilé', 'rödspättafilé', 'greve',
};

/// What is bought beside food, so a slip in it is found too.
const householdGoods = {
  'toalettpapper', 'hushållspapper', 'diskmedel', 'tvättmedel', //
  'sköljmedel', 'maskindiskmedel', 'disktablett', 'disktabletter',
  'disktrasa', 'disktrasor', 'diskborste', 'diskborstar', 'tvättsvamp',
  'soppåse', 'soppåsar', 'fryspåse', 'fryspåsar', 'plastpåsar', 'plastfolie',
  'aluminiumfolie', 'bakplåtspapper', 'servett', 'servetter', 'blöja',
  'blöjor', 'våtservetter', 'plåster', 'tandkräm', 'tandborste',
  'tandborstar', 'tandtråd', 'schampo', 'balsam', 'duschtvål', 'handtvål',
  'deodorant', 'rakhyvel', 'rakhyvlar', 'bindor', 'tamponger', 'kattmat',
  'kattsand', 'hundmat', 'hundgodis', 'batteri', 'batterier', 'glödlampa',
  'glödlampor', 'tändstickor', 'värmeljus', 'stearinljus', 'kaffefilter',
};
