# BUT-2647: lagat recept syns i vänners flöde även utan foto

Beslut: Malin 2026-12-22, kort cmsg_01F5P6nMEdkertEC5ocVYr7STEEvsrQ7NXDP6uGiqD1u9p, "Även lagat utan foto".

## A. Avgöranden

1. **En rad per rätt och dag.** Radens id är `cooked_<uid>_<receptid>_<åååå-mm-dd>` och `createdAt` är
   lagningstiden. "Lagat idag" räknar redan en lagning per rätt och dag. Ett foto samma dag uppdaterar
   raden; ett "Lagat idag" efter ett foto nekas av reglerna (`createdAt` får inte ändras), så fotoraden
   står kvar. Inga läsningar, ingen regeländring. *Alternativ:* bära lagningens id till fotot; kräver
   ändring i tre fotovägar och i offlinekön, och tappar kopplingen när appen startas om.
   Kostnad: foto efter midnatt ger en egen rad, och ett andra foto samma dag ersätter det första i flödet.
2. **"Hur gick veckan" skickar inget till flödet.** Svaret gäller upp till sju middagar i efterhand,
   är ett sätt att räkna av skafferiet, och den tysta avräkningen är ingens tryck. Reglerna tar dessutom
   bara emot en rad per två sekunder. Malin kan ändra det.
3. **Ångra tar bort hela raden**, även om ett foto hann läggas till. Fotot ligger kvar på receptet.
   Hade ett foto redan skapat raden före "Lagat idag" står den raden kvar.
4. **Bilden:** receptets första bild, bara när receptet är ens eget (`createdBy`) och aldrig en bild ur en
   annan användares mapp eller en `shared_`-kopia (BUT-2618). Samma spärr läggs på delningsraden.
5. **Rättas i samma filer, fanns redan före ändringen:**
   - Ett foto med "Bara jag" skickades till alla vänners flöde. Det skickas inte längre.
   - "Dela med den här vännen" gick genom gruppdelningens väg och syntes för alla vänner. Raden skrivs nu
     bara när en grupp är vald.

Svagaste punkten: två rätter som markeras utan nät skickas inom två sekunder när nätet kommer, och då
nekar regeln den andra raden. Lagningen sparas ändå. Att lösa det kräver en regeländring.

## B. Ordning

1. `ActivityFeedService`: `emitCooked`, `emitCookedPhotos`, `retractCooked`; repository: `updateExtraData`,
   `removeEvent`.
2. `CookRecordManager`: skickar raden när lagningen är sparad, eller efter två sekunder utan svar (utan nät
   köas den bredvid lagningen). Ångra på samma sätt.
3. `CookSnapService.announceCookSnap` använder `emitCookedPhotos`; ett köat foto räknas till dagen det togs.
4. Flödeskortet: en lagad rätt utan bild får den vanliga tomma bildrutan.
5. Texter, liggare, tester.

## C. Mekaniskt

Genererad l10n, testattrapper. Inga ändringar i `firestore.rules` eller `functions/`.

## Kontroll

Enhetstester för service, repository, manager, foto och kö; widgettest för kortet; reglerna körda i
emulatorn med exakt de skrivningar appen gör; `flutter analyze`; `node tools/check_loften.mjs`.

## Måste lösas före merge

Integritetspolicyn är ändrad till 1.66 (stycket "Lagade recept"). Malin godkänner ordvalet före merge.

## What this means in plain language

- När du markerar ett recept som lagat ser dina vänner det i Flöde, även utan foto. De ser rättens namn och
  receptets bild om receptet är ditt eget (för ett importerat recept webbplatsens bild).
- Betyg och anteckningar följer aldrig med.
- Lägger du till ett foto samma dag hamnar det på samma rad, så att rätten inte syns två gånger. <!-- claim-lint:ok plain-language summary of this change, not a code count -->
- Trycker du Ångra försvinner raden.
- Har du stängt av aktivitet i flödet, eller bara "När jag lagar ett recept", skickas inget.
- Svaren i "Hur gick veckan" syns inte för vännerna.
- Två fel rättas: foton märkta "Bara jag" och recept du delat med en enda vän syntes för alla vänner. <!-- claim-lint:ok plain-language summary of this change, not a code count -->
- Risken är liten: går något fel saknas en rad i flödet, men lagningen är alltid sparad.
