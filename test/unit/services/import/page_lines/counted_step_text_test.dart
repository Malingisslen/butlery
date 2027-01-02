/// Serving tips and what a step calls optional hold back no "free from", and
/// food put on the dish, in it or under it does (Malin 2027-01-01 and
/// 2027-01-02). Through the app's own tagger over the committed registry.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/page_lines/counted_step_text.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'registry_allergens.dart';

const _rows = ['500 g potatis', '1 gul lök', '1 krm salt'];

const _tips = [
  'Servera med ostpaj.',
  'Servera med ett gott bröd.',
  'Serveras gärna med pasta och en sallad.',
  'Servera soppan med smör och bröd.',
  'Servera till stekt fisk.',
  'Servera med riven ost.',
  'Servera med en klick crème fraiche.',
  'Servera med pitabröd och tzatziki.',
  'Servera burgarna med hamburgerbröd, ost och dressing.',
  'Serveras gärna med rostade mandelflarn.',
  'Servera med vispad grädde eller glass.',
  'Servera i djupa tallrikar med bröd.',
  'Servera genast med bröd och ost.',
  'Servera med t.ex. bröd och ost.',
  'Servera med bröd och toppa med persilja.',
  'Servera med bröd, rör ner persiljan.',
  'Servera till 4 personer med bröd.',
  'Servera bröd till.',
  'Serveras med fördel med rostat bröd.',
  'Smaka av med salt och servera med bröd.',
  'Bryn löken, sänk värmen och servera med kokt pasta.',
  'Servera gärna med bröd om du vill.',
  'Servera med pasta (valfritt).',
  'Ris med mandelflarn är gott till.',
  'Passar till lax eller räkor.',
  'Passar bra till grillad fisk.',
  'Passar utmärkt tillsammans med nybakat bröd.',
  'Nybakat bröd passar bra till.',
  'Ostpaj är gott till.',
  'Jättegott till fisk.',
  'Tillbehör: bröd och smör',
  'Ett bra tillbehör är scones.',
  'Serveringsförslag: pasta med pesto',
  'Serve with crusty bread.',
  'Serve the soup with garlic bread and butter.',
  'Serve with grated parmesan.',
  'Serve with a dollop of sour cream.',
  'Serve with rice and almond flakes.',
  'Rice with almond flakes goes well with it.',
  'Serve alongside toasted bread.',
  'Serve with your favourite bread.',
  'Servera med en skiva bröd med ost.',
  'Serve bread on the side.',
  'Serve in bowls with crusty bread.',
  'Goes well with fish.',
  'Pairs well with pasta.',
  'Serveringstips: en klick yoghurt och rostade nötter vid sidan om.',
  'Serving tip: smoked trout.',
  'Ät den med knäckebröd och ost.',
  'Vi äter den alltid med pasta.',
  'Njut av den med ett gott bröd.',
  'Best enjoyed with sourdough bread.',
  'Den är god med knäckebröd till.',
  'Delicious with garlic bread.',
  'Lovely with oven-baked salmon.',
  'Perfekt som tillbehör till lax.',
  'Great as a side dish to grilled fish.',
  'Till maten serveras bröd och smör.',
  'Bröd passar bra att servera till.',
  'Bread and butter are great to serve with this.',
  'Works well with noodles.',
  'Accompany with buttered bread.',
  'A slice of cheddar on the side makes it complete.',
  'Serve with vanilla ice cream.',
  'Serveras förslagsvis med bröd och ost.',
  'Servera omedelbart med pasta.',
  'Servera direkt från ugnen med bröd.',
  'Servera nygräddade med smör och ost.',
  'Servera med smulad fetaost.',
  'Servera med finriven parmesan.',
  'Servera med potatismos och sås.',
  'Servera med pommes frites och bearnaisesås.',
  'Servera med ett glas kall mjölk.',
  'Servera med ris och naanbröd 🔥',
  'Steg 3: Servera med kall mjölk.',
  'Servera med en sallad på blekselleri och valnötter.',
  'Servera med en gryta på jordnötter och kokosmjölk.',
  'Servera med en röra av räkor och majonnäs.',
  'Servera med bröd att doppa i såsen.',
  'Servera med bröd till doppning.',
  'Servera med gott bröd att suga upp såsen med.',
  'Gott att doppa bröd i!',
  'Perfekt att doppa bröd i såsen.',
  'Nybakat bröd är gott att doppa i såsen.',
  'Den här såsen gör sig bra till sushi med sojasås.',
  'Passar lika bra till musslor som till kyckling.',
  'Passar både till fisk och räkor.',
  'Den är lika god med pasta som med ris.',
  'Passar även till fisk.',
  'Den är god till lax.',
  'Fungerar fint till fisk.',
  'Funkar bra med pasta också.',
  'Smakar bäst med nybakat bröd.',
  'Komplettera med bröd.',
  'Vi åt den med pasta och ost.',
  'Till detta passar ost och kex.',
  'Till detta serverar vi bröd.',
  'Till grytan passar pasta.',
  'Som tillbehör passar pasta.',
  'Till efterrätt passar en chokladmousse.',
  'Rosta gärna lite bröd att servera till.',
  'Värm brödet och servera till.',
  'Bjud på nybakat bröd till.',
  'Ha gärna bröd till.',
  'Bröd serveras till.',
  'Nybakat bröd är ett måste till.',
  'Ett glas mjölk till är gott.',
  'Med en skiva västerbottensost till blir det perfekt.',
  'Med ett gott bröd till blir det en hel måltid.',
  'Lovely alongside a prawn tart.',
  'Best enjoyed with an egg salad.',
  'Serve with a celery and walnut salad.',
  'Serve with a peanut and coconut milk stew.',
  'Serve with boiled eggs, herring and crispbread.',
  'Serve with crumbled feta.',
  'Serve with bread and gravy.',
  'Serve hot with crusty bread for dipping.',
  'Serve with crusty bread to mop up the sauce.',
  'Great for dunking bread into!',
  'Warm bread is perfect for dipping.',
  'Works just as well with rice.',
  'Goes well with both fish and chicken.',
  'Tastes great with crusty bread.',
  'Enjoy with a glass of milk.',
  'Naan is served with the curry.',
  'Toast some bread to serve alongside.',
  'Warm the naan and serve alongside.',
  'Offer bread on the side.',
  'Suggested sides: garlic bread, pasta.',
  'A chocolate mousse makes a good dessert to follow.',
  'For dessert, serve ice cream.',
];

const _optional = [
  'Toppa med parmesan om du vill.',
  'Toppa med parmesan, om så önskas.',
  'Toppa gärna med riven ost.',
  'Toppa gärna soppan med riven ost och rostade nötter.',
  'Toppa gärna med parmesan före servering.',
  'Strö över hackade nötter (valfritt).',
  'Strö gärna över nötter.',
  'Tillsätt gärna lite mjölk.',
  'Ringla gärna över crème de balsamico.',
  'Rör ner grädde om du vill.',
  'Toppa med 1 dl riven ost om du vill.',
  'Valfritt: toppa med ost.',
  'Om du vill kan du toppa med parmesan.',
  'Servera gärna med parmesan på toppen.',
  'Top with parmesan, optional.',
  'Top with walnuts if you like.',
  'Optional: sprinkle with parmesan.',
  'Garnish with walnuts if desired.',
];

/// Put on the dish, into it or under it, or not plainly one of the above.
final _counted = [
  // Put on by the same sentence, whatever order its words are in.
  'Servera med nötter och sedan strö dem över.',
  'Servera med nötter och sen strö över.',
  'Servera med parmesan och därefter riv den över.',
  'Serve with walnuts and then scatter them over.',
  'Servera med nötter, sedan strö över.',
  'Servera med nötter, strö över och persilja.',
  'Servera med nötter och strö över med persilja.',
  'Servera med nötter och blanda med persilja.',
  'Servera med nötter och sedan blanda ner.',
  'Servera med parmesan, finriven, över.',
  'Garnera och servera med nötter.',
  // Participles that say it is put on or in.
  'Servera överstrött med nötter.',
  'Servera överöst med parmesan.',
  'Servera med nötter nedblandade.',
  'Servera med nötter uppblandade.',
  'Servera med grädde ivispad.',
  'Serve strewn with walnuts.',
  'Servera beströdd med mandel.',
  'Servera insmord med smör.',
  'Servera täckt med ost.',
  'Serveras dold under ost.',
  'Serve smothered with cheese.',
  'Serve with cheese melted over.',
  'Servera med ägg, hackat och utspritt.',
  'Servera med mandel: strö den över.',
  'Servera med mandel, som topping.',
  'Serve with cream, then pour it in slowly.',
  'Passar bra med smör i degen.',
  'Mandel är gott till och ovanpå.',
  'Till soppan serveras ost, riven över.',
  'Cheese on the side or stirred in.',
  // "Gärna" about how much.
  for (final much in ['rikligt', 'generöst', 'extra mycket', 'ordentligt'])
    'Toppa gärna $much med nötter.',
  'Avsluta gärna rikligt med parmesan.',
  'Garnera gärna rikligt med nötter.',
  'Strö gärna rikligt med nötter över.',
  'Tillsätt gärna mjölk, lite i taget.',
  'Toppa gärna frikostigt med ost.',
  'Toppa gärna med ost i ett tjockt lager.',
  'Om du vill, toppa med nötter, massor.',
  'Toppa med mandel om du vill, annars med hasselnötter.',
  'Toppa med hackade hasselnötter.',
  // Optional words beside food the dish already has some of, or has spoken of.
  'Toppa gärna med extra ost.',
  'Toppa gärna med nötterna.',
  'Toppa med parmesanen om du vill.',
  'Strö över riven ost.',
  'Ringla över smält smör.',
  'Rör ner grädden.',
  'Tillsätt grädden.',
  'Garnera med räkor.',
  'Servera med riven parmesan på toppen.',
  'Servera med bröd och parmesan på toppen.',
  'Servera med parmesan över.',
  'Servera med parmesan strödd över.',
  'Servera genast, toppad med nötter.',
  'Servera soppan toppad med nötter.',
  'Servera blandad med pesto.',
  'Servera med nötter till garnering.',
  'Servera med grädde i soppan.',
  'Servera med ost som du river över.',
  'Servera med parmesan och strö den över pastan.',
  'Servera med parmesan. Strö över.',
  'Servera med bröd och toppa med ost.',
  'Servera med bröd, rör ner grädden.',
  'Servera i skålar och avsluta med grädde.',
  'Servera med 1 dl grädde.',
  'Servera med nötterna.',
  'Servera med den rivna osten.',
  'Servera med ost- och skinksalladen.',
  'Servera pastan med lax.',
  'Servera smörstekt fisk.',
  'Servera med en sås gjord på grädde och ost.',
  'Servera med sås: blanda yoghurt och vitlök.',
  'Serve with the walnuts.',
  'Serve with parmesan on top.',
  'Serve topped with walnuts.',
  'Serve drizzled with butter.',
  // What it is served in or on.
  'Servera i pitabröd.',
  'Servera i pitabröd med tzatziki.',
  'Servera på rostat bröd.',
  'Servera gärna på rostat bröd.',
  'Servera i hamburgerbröd med ost och dressing.',
  'Servera mellan två brödskivor.',
  'Servera på nudlar.',
  'Servera över pasta.',
  'Lägg upp på tortillabröd.',
  'Serve in pita bread.',
  'Serve on toast.',
  'Serve in tortillas.',
  'Serve over rice noodles and egg noodles.',
  // A verb no list knows puts in what follows it.
  'Servera med bröd och bryt i fetaost.',
  'Servera med ris och hyvla parmesan.',
  'Servera med ris och skiva mozzarella.',
  'Servera med ris, smält smör och salta.',
  'Serve with rice and slice cheese.',
  'Servera med ris och karva ner parmesan.',
  'Servera med ris, cashewnötter rör du ner sist.',
  'Servera först när du rört ner jordnötssmör.',
  'Servera först när du rört ner jordnötssmör med salt.',
  'Rör ner mandel, det är gott till.',
  'Servera med ris\nRör ner mandel',
  // "Gärna" and "om du vill" about how, how much or something else.
  'Toppa med nötter, gärna rostade.',
  'Vänd ner mandeln, gärna precis före servering.',
  'Strö över mandel, grovhackad om du vill.',
  'Rör ner jordnötssmöret, mer om du vill.',
  'Häll i grädden, extra mycket om du vill ha den tunnare.',
  'Toppa med mandel som du rostat om du vill.',
  'Om du vill rosta mandeln först, gör det. Strö över.',
  'Om du vill, toppa med persilja, rör ner grädden och servera.',
  'Tillsätt sojan (valfri mängd).',
  'Season with soy sauce to taste.',
  'Season with soy sauce as you like.',
  'Rör ner osten, gärna i omgångar.',
  'Rör gärna ner osten lite i taget.',
  'Tillsätt vätska, gärna mjölk.',
  'Toppa med nötter och persilja om du vill.',
  'Toppa med smör eller ost om du vill.',
  'Om du vill ha det krämigare, rör ner grädde.',
  'Stek gärna i smör.',
  'Stek löken i smör om du vill.',
  'Byt grädden mot mjölk om du vill.',
  'Rör ner grädde och toppa gärna med persilja.',
  'Toppa med ost och salta om du vill.',
  // Eaten, good or served with, and still on the dish or in it.
  'Ät med nötter strödda över.',
  'Ät pastan med ost.',
  'Njut av den med grädde i.',
  'Enjoy topped with walnuts.',
  'God med nötter på toppen.',
  'Delicious with walnuts on top.',
  'Den blir extra god med lite smör.',
  'Såsen blir godare med grädde.',
  'It tastes better with butter.',
  'Till såsen används smör.',
  'Till degen passar vetemjöl bäst.',
  'Lägg osten vid sidan om.',
  'Accompany with the walnuts.',
  'Works with butter instead.',
  'Scatter the croutons on top!',
  'Strö skorpor över.',
  // Baked food that is no dish to the lists.
  'Toppa med krossade digestivekex.',
  'Bred på rån.',
  'Lägg i strutar.',
  // A side is one only when the sentence leaves it beside the dish.
  'Servera med en sallad på valnötter på toppen.',
  'Servera med en sallad på knäckebröd med ost.',
  'Servera med en röra på rostat bröd.',
  'Servera med en gryta på bröd.',
  'Servera med en sallad på tomat och riv över parmesan.',
  'Toppa med en röra av räkor och majonnäs.',
  'Servera med sås på grädde och ost.',
  'Servera med sås: rör ihop yoghurt och senap.',
  'Servera med smulad fetaost över.',
  'Serve with feta crumbled over.',
  'Serve over a prawn curry.',
  'Servera med ris och ost 🔥 på toppen.',
  'Servera med nötter 🔥 strö över!',
  'Steg 3: Toppa med ost.',
  'Servera med nötter och blanda i sås.',
  'Servera med nötter, rör i gryta.',
  'Servera med nötter och blanda i sallad.',
  'Servera med räkor, lägg i sallad.',
  'Servera med nötter och vänd i dressing.',
  'Servera med nötter och rör i såsen.',
  'Servera med räkor och lägg i salladen.',
  'Servera med nötter och häll över sallad.',
  'Serve with walnuts and pour over salad.',
  'Serve with walnuts and stir in sauce.',
  'Serve with walnuts and stir in salad.',
  'Servera både i och med ost.',
  'Servera direkt från ugnen toppad med ost.',
  'Servera med ett glas mjölk i såsen.',
  'Servera soppan med ost i.',
  'Rör ner grädde i soppan och servera med bröd.',
  // Dipped before it is served, or what it is dipped in.
  'Gott att doppa i choklad.',
  'Gott att doppa kakorna i choklad.',
  'Gott att doppa bröd i och toppa med ost.',
  'Jordgubbar är gott att doppa i choklad.',
  'Servera med jordgubbar att doppa i choklad.',
  'Ägg är bra att doppa i.',
  'Egg and flour are good for dipping.',
  'Servera med bröd doppat i ägg.',
  'Perfect for dipping the chicken in the egg.',
  // Made ready for the dish.
  'Rosta nötter att servera på toppen.',
  'Rosta nötter att strö över.',
  'Rosta bröd att servera röran på.',
  'Toast some bread to serve it on.',
  'Stek räkor och servera till pasta.',
  'Stek räkorna och servera till.',
  'Grill the halloumi and serve alongside.',
  'Stek bacon att servera till och smula över.',
  'Gör en vinägrett med senap att servera över.',
  'Värm mjölk och ha till degen.',
  'Ha gärna lite mer smör till.',
  'Ställ fram smör.',
  'Skiva ost och servera på brödet.',
  // "Till" that says more of it, or what it goes into.
  'Med lite smör till blir det perfekt.',
  'Med ett ägg till blir det perfekt.',
  'Med smör i blir det perfekt.',
  'Med en skiva ost till blir det krämigare.',
  'Med en näve nötter till toppning är det perfekt.',
  'Ett ägg till är perfekt.',
  'Ost serveras till gratinering.',
  'Räkor serveras till pastan.',
  'Räkor är ett måste i.',
  'Till grytan passar fläsk.',
  'Till såsen passar smör.',
  'Till soppan passar grädde.',
  'Till maten passar smör i såsen.',
  'Till detta vispar du grädde.',
  'Som topping passar nötter.',
  // Which kind to use, or what to swap for.
  'Smakar bäst med riktigt smör.',
  'Tastes best with real butter.',
  'Smakar extra gott med jordnötssmör i såsen.',
  'Best with cheese on top.',
  'Komplettera med ost.',
  'Funkar bra med mandelmjöl.',
  'Works just as well with almond flour instead.',
  'Passar lika bra med räkor i som med kyckling.',
  'Den är lika god med nötter på som utan.',
  // On the dish, in it or under it.
  'Nötter gör sig bra på toppen.',
  'Ost gör sig bra i såsen.',
  'Cheese is served on the curry.',
  'Prawns are served with the pasta.',
  'Vi åt den med ost rivet över.',
  'Cream makes a good dessert.',
  'Nuts make a good topping.',
  'For dessert, serve with nuts on top.',
  'Till förrätt serveras räkor på toast.',
  'Top with chicken.',
  // What the dish can be made with, and a part of it that a step makes ready.
  'Passar lika bra med räkor som med kyckling.',
  'Passar lika bra med jordnötssmör som med tahini.',
  'Det är lika gott med mandelmjölk som med vatten.',
  'Lika gott med smör som med olja.',
  'Works just as well with peanut butter.',
  'This works equally well with prawns.',
  'Den gör sig bäst med riktigt smör.',
  'Gör sig även bra med räkor.',
  'Goes just as well with prawns.',
  'Make a peanut sauce to serve alongside.',
  'Gör en röra av yoghurt och ägg att servera till.',
  'Gör en sallad av räkor och majonnäs och servera till.',
  'Rosta nötter och servera till.',
  'Rosta sesamfrön att servera till.',
  'Stek räkor att ha till.',
  'Koka ägg och servera till.',
  'Toast some walnuts to serve with it.',
  'Perfekt att doppa fisk i.',
  'Perfekt att doppa räkor i.',
  'Passar även med räkor.',
  'Passar också med jordnötssmör.',
  'Passar lika bra ihop med räkor.',
  'Passar lika fint med cashewnötter.',
  'Funkar lika bra med mandelmjölk.',
  'Fungerar även med vetemjöl.',
  'Går lika bra med räkor.',
  'Den blir lika god med räkor.',
  'Den är minst lika god med räkor.',
  'Den är lika god med grädde.',
  'Den är även god med räkor.',
  'Den är god med räkor också.',
  'Gott med riktigt smör.',
  'Goda med äkta parmesan.',
  'Jättegott även med räkor.',
  'Lika bra med smör som utan.',
  'Servera lika gärna med räkor.',
  'Ät den lika gärna med räkor.',
  'Tillbehör: lika gott med räkor.',
  'Just as good with prawns.',
  'It is just as good with prawns.',
  'Equally delicious with prawns.',
  'Also delicious with prawns.',
  'Delicious with prawns too.',
  'Great with prawns instead.',
  'Lovely with real butter.',
  'Good with proper butter.',
  'Works well with almond milk.',
  'Works well with peanut butter.',
  'Works beautifully with prawns.',
  'Works great with cream cheese.',
  'Works really well with soy milk.',
  'Pairs equally well with prawns.',
  'Pairs just as well with prawns as with chicken.',
  'Goes as well with prawns as with chicken.',
  'Goes equally well with walnuts.',
  'As good with butter as with oil.',
  'Gör sig bra med räkor.',
  'Gör sig bra med jordnötter.',
  'Gör sig fint ihop med ost.',
  'Smakar lika bra med räkor.',
  'Tastes just as good with butter.',
  'Gör en jordnötssås att servera till.',
  'Gör en nudelsallad med jordnötter att servera till.',
  'Gör en pastasallad med räkor att ha till.',
  'Baka ett ostbröd att servera till.',
  'Baka ett valnötsbröd att servera till.',
  'Koka pasta med räkor och servera till.',
  'Värm hollandaisesås och servera till.',
  'Stek halloumi och servera till.',
  'Stek halloumi att äta till.',
  'Grilla laxen och servera till.',
  'Rosta mandel att servera till.',
  'Rosta mandel och pinjenötter och servera till.',
  'Koka grädde och smör att servera till.',
  'Förbered en dressing på senap att servera till.',
  'Make a prawn salad to serve alongside.',
  'Make an egg salad to serve alongside.',
  'Make a walnut pesto to serve with it.',
  'Make a cheese bread to serve alongside.',
  'Make peanut noodles to serve alongside.',
  'Bake a walnut bread to serve alongside.',
  'Bake a cheesecake to serve alongside.',
  'Cook prawns to serve alongside.',
  'Boil eggs and serve alongside.',
  'Grill halloumi to have with it.',
  'Prepare a tahini dressing to serve with it.',
  'Prepare a yoghurt sauce and serve on the side.',
  'Steam mussels and serve alongside.',
  'Toast almonds and serve on the side.',
  'Toast bread and walnuts to serve alongside.',
  'Gott att doppa räkorna i.',
  'Perfekt att doppa kyckling i.',
  'Gott att doppa torsk och räkor i.',
  'Great for dipping prawns in.',
  'Good for dunking fish into.',
  'Toppen med räkor istället för kyckling.',
  'Prova med räkor istället.',
  'Byt gärna ut mot räkor.',
  'Jag använde räkor istället.',
  'Passar bra med räkor i stället för kyckling.',
  'Goes well with prawns instead of chicken.',
  'Vill du ha mer protein passar räkor bra.',
  'Delicious with a walnut bread, also in the dough.',
  'Räkor passar lika bra till.',
  'Jordnötssmör är lika gott till.',
  'Räkor passar också bra till.',
  'Prawns go just as well with it.',
  'Prawns are equally good with this.',
  'Räkor gör sig lika bra till.',
  'Fry some prawns on the side.',
  'Make a peanut sauce on the side.',
  'Gör en röra av ägg vid sidan av.',
  'Gör en sås av jordnötter som passar till fisk.',
  'Koka räkor bredvid.',
  'Smält smör och servera bredvid.',
  'Vispa grädde och servera till.',
  'Vispa grädde att servera till.',
  'Hacka nötter och servera till.',
  'Mixa jordnötter till en sås att servera till.',
  'Fräs räkor och servera till.',
  'Blanda yoghurt och vitlök och servera till.',
  'Rör ihop yoghurt och senap att servera till.',
  'Mix yoghurt and mustard to serve alongside.',
  'Whip some cream to serve alongside.',
  'Fry some prawns to serve alongside.',
  'Chop walnuts and serve alongside.',
  'Serve just as well with prawns.',
  'Enjoy just as much with prawns.',
  'Passar alldeles utmärkt med räkor istället.',
  'Det går lika bra att servera med räkor.',
  'Den kan lika gärna serveras med räkor.',
  'Du kan lika väl servera den med räkor.',
  'Räkor passar lika bra att servera till.',
];

/// The dish of the recipe itself, where a sentence speaks of it.
String _titleOf(String text) => text.contains('soppan')
    ? 'Soppa'
    : text.contains('soup')
    ? 'Soup'
    : text.contains('burgarna')
    ? 'Grillade burgare'
    : 'Mormors bästa';

void main() {
  late AllergenReader read;
  late TaggingService tagger;

  setUpAll(() async {
    final registry = await registryAllergens();
    read = registry.allergensOf;
    tagger = registry.tagger;
  });

  Future<bool> doubt(
    List<String> texts, {
    List<String> rows = _rows,
    String title = 'Mormors bästa',
  }) => LeftOutFood(read, title: title).mentionsLeaveDoubt(texts, rows);

  for (final text in _tips) {
    test(
      'tip: $text',
      () async => expect(await doubt([text], title: _titleOf(text)), isFalse),
    );
  }

  for (final text in _optional) {
    test(
      'optional: $text',
      () async => expect(await doubt([text], title: _titleOf(text)), isFalse),
    );
  }

  for (final text in _counted) {
    test(
      'counts: $text',
      () async => expect(await doubt([text], title: _titleOf(text)), isTrue),
    );
  }

  test('a tip counts when the next sentence or step puts it on', () async {
    for (final after in const [
      'Strö sedan över.',
      'Strö generöst över.',
      'Strö rikligt över.',
      'Strö ett tjockt lager över.',
      'Riv sedan över.',
      'Häll försiktigt över.',
      'Rör försiktigt ner.',
      'Scatter generously over.',
      'Sedan strör du över dem.',
      'Fördela jämnt över grytan.',
      'Dessa strös över.',
      'De ska strös över grytan.',
      'Alltihop strös över.',
      'These go on top.',
      'Hacka dem. Strö över.',
      'Hacka fint.',
      'Skär i tunna skivor.',
      'Späd vid behov.',
      'Låt dem smälta.',
      'Spara lite till att strö på.',
      'Allra sist hamnar de ovanpå.',
      // Other food named in the same sentence.
      'Riv den över och toppa med basilika.',
      'Riv över och dekorera med basilika.',
      'Strö dem över tillsammans med persilja.',
      'Strö över tillsammans med persilja.',
      'Strö över dem och lite persilja.',
      'Hacka dem, blanda med persilja och strö över.',
      'Rör ner dem tillsammans med spenaten.',
      'Riv lite över varje portion och ringla över olivolja.',
      'Häll den över och strö på kanel.',
      'Smula det över och avsluta med gräslök.',
      'Grate it over and add basil.',
      'Scatter them over with the parsley.',
      'Strö över och garnera med persilja.',
      'Strö persiljan och dem över.',
      'Strö dem över salladen och persiljan.',
      'Blanda med persilja.',
      'Divide among the plates and drizzle with olive oil.',
      'Lägg några på varje tallrik bredvid löken.',
      'Toppa med persilja och strö över.',
      'Press them gently onto the surface.',
    ]) {
      for (final tip in const ['Servera med nötter.', 'Serve with walnuts.']) {
        expect(await doubt(['$tip $after']), isTrue, reason: '$tip $after');
        expect(await doubt([tip, after]), isTrue, reason: '$tip | $after');
      }
    }
    for (final after in const [
      'Strö över persilja.',
      'Strö persilja över.',
      'Toppa med persilja och ringla över olivolja.',
      'Garnera med persilja och servera.',
      'Krydda med salt och peppar.',
      'Koka löken i 10 minuter under tiden.',
      'Förvara resten i kylen.',
      'Skär potatisen i mindre bitar.',
      'Smaklig måltid!',
      'Häll över dressing.',
      'Rör ner löken.',
    ]) {
      expect(
        await doubt(['Servera med nötter. $after']),
        isFalse,
        reason: after,
      );
    }
  });

  test('a tip holds when the next step puts it on', () async {
    expect(await doubt(['Servera med nötter.', 'Strö över.']), isTrue);
    expect(
      await doubt(['Strö över.', 'Servera med nötter.', 'Strö över.']),
      isTrue,
    );
    expect(await doubt(['Servera med nötter.', 'Salta.']), isFalse);
  });

  test('bread the lists do not have counts when food is put in it', () async {
    for (final text in const [
      'Vik ihop tunnbrödet runt fyllningen och ät direkt.',
      'Värm pitabröden och servera i dem.',
      'Lägg röran på rågbrödet.',
      'Servera i frallor.',
      'Dela baguetten och fyll den.',
      'Serve in warm pitta with shredded lettuce.',
      'Serve in flatbreads.',
      'Serve in rolls.',
      'Tuck into soft rolls.',
      'Fill the pittas.',
      'Serve on crostini.',
    ]) {
      expect(await doubt([text]), isTrue, reason: text);
      expect(
        await doubt([text], rows: [..._rows, '3 dl vetemjöl']),
        isFalse,
        reason: '$text with gluten in a row',
      );
      expect(
        await doubt([text], rows: [..._rows, '4 glutenfria pitabröd']),
        isFalse,
        reason: '$text with the bread in a row',
      );
    }
    for (final text in const [
      'Servera med frallor och smör.',
      'Serve with warm pittas.',
      'Värm pitabröden och servera till.',
      'Roll the meat into balls and shape into rolls.',
    ]) {
      expect(await doubt([text]), isFalse, reason: text);
    }
    expect(
      await doubt(['Låt fröbrödet svalna.'], title: 'Glutenfritt fröbröd'),
      isFalse,
    );
  });

  test('soup is the recipe also when its title does not say so', () async {
    for (final text in const [
      'Servera soppan med bröd och smör.',
      'Soppan är extra god med knäckebröd till.',
      'Serve the soup with crusty bread.',
    ]) {
      expect(await doubt([text], title: 'Minestrone'), isFalse, reason: text);
    }
    for (final text in const [
      'Servera pizzan med ost.',
      'Häll soppan över rostat bröd och servera.',
      'Servera fisksoppan med bröd.',
      'Servera soppan i brödet med ost.',
      'Soppan toppas med ost.',
    ]) {
      expect(await doubt([text], title: 'Minestrone'), isTrue, reason: text);
    }
  });

  test('a dessert named like the recipe is the recipe', () async {
    const text = 'Till efterrätt passar äppelpaj med mandel.';
    expect(await doubt([text], title: 'Äppelpaj'), isTrue);
    expect(await doubt([text]), isFalse);
  });

  test('a newly known tip counts when the next sentence puts it on', () async {
    for (final text in const [
      'Servera med en sallad på nötter. Strö över.',
      'Servera med nötter. Vänd i dressing.',
      'Servera med räkor. Blanda i sallad.',
      'Servera med räkor. Häll över sallad.',
      'Serve with walnuts. Stir into salad.',
      'Gott att doppa bröd i. Lägg det sedan i soppan.',
      'Rosta bröd att servera till. Lägg röran på.',
      'Värm brödet och servera till. Fyll det med röran.',
      'Med en skiva ost till blir det perfekt. Lägg den på soppan.',
      'Naan is served with the curry. Spoon the curry onto it.',
      'Servera med räkor också. Lägg dem ovanpå.',
    ]) {
      expect(await doubt([text]), isTrue, reason: text);
    }
  });

  test('the recipe named in its title is served with a tip', () async {
    for (final (title, text) in const [
      ('Rabarberpaj', 'Servera rabarberpajen med vaniljsås.'),
      ('Rhubarb pie', 'Serve the rhubarb pie with custard.'),
      ('Linssoppa', 'Soppan är extra god med knäckebröd till.'),
    ]) {
      expect(await doubt([title, text], title: title), isFalse, reason: text);
    }
  });

  test('the title is read whole', () async {
    for (final title in ['Lax serverad med nötter', 'Gryta med muffins']) {
      expect(await doubt([title], title: title), isTrue, reason: title);
    }
  });

  test('the last step is not read on into the first of a second telling', () {
    List<String> counted(List<String> texts) =>
        CountedStepText.of(texts, title: 'Gryta');
    const steps = ['Strö över.', 'Servera med nötter.'];
    expect(
      counted([...steps, CountedStepText.again, ...steps]).last,
      'Servera med  – .',
    );
    expect(
      counted([...steps, CountedStepText.again, ...steps])[1],
      'Servera med  – .',
    );
    expect(counted([...steps, ...steps])[1], 'Servera med nötter.');
  });

  test('only the food that is a tip or optional is taken out', () {
    expect(
      CountedStepText.without(
        'Servera med nötter. Skär kycklingen i mindre bitar.',
      ),
      'Servera med  – . Skär kycklingen i mindre bitar.',
    );
    expect(
      CountedStepText.without(
        'Servera med nötter.\nVariationer på kycklinggryta med curry',
      ),
      'Servera med  – .\nVariationer på kycklinggryta med curry',
    );
    expect(
      CountedStepText.without('Servera med bröd och toppa med ost.'),
      'Servera med  –  och toppa med ost.',
    );
    expect(
      CountedStepText.without('Toppa med nötter, och ost om du vill.'),
      'Toppa med nötter, och  –  om du vill.',
    );
  });

  test('a saved recipe: a tip, food put on, and a row', () async {
    Future<TriState> milk(String step, [List<String> more = const []]) async {
      final tags = await tagger.readTags(
        Recipe.personal(
          title: 'Rotmos',
          description: '',
          mealType: 'Middag',
          ingredients: [..._rows, ...more],
          instructions: [step],
        ),
      );
      return tags!.getAllergenStatus('mjölk');
    }

    for (final tip in ['Servera med ost.', 'Toppa med ost om du vill.']) {
      expect(await milk(tip), TriState.free, reason: tip);
      expect(await milk(tip, ['100 g ost']), TriState.contains, reason: tip);
    }
    expect(await milk('Toppa med ost.'), TriState.unknown);
    expect(await milk('Servera på ostpaj.'), TriState.unknown);
  });
}
