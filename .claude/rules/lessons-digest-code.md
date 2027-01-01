---
paths:
  - "lib/**"
  - "functions/**"
  - "firestore.rules"
  - "firestore.indexes.json"
  - "scripts/**"
  - "tools/**"
---

# Lessons Digest — code and Firebase

Lessons that only bind while writing app, Cloud Functions or Firestore code. Counted by the
same drift tripwire as the core digest (`knowledge.digestFiles`).

- An ARB edit rewrites the WHOLE file … compare KEY SETS against `git show HEAD:<file>` as JSON before staging any shared generated file (BUT-1783)
- A deploy that DELETES many Cloud Run services … verify per-function `state` from `--json` after any deploy that removes services (2026-08-03)
- A model field that reaches Firestore is a RULES change too — `hasOnly` fails CLOSED in silence. (BUT-1482)
- A rules block that ATTESTS on a parent document must first establish WHERE and WHEN that parent is written (2026-08-12)
- Dart RegExp `\b` is ASCII-only — bound Swedish tokens with explicit lookarounds
- Firestore `sum()`/`average()` with a filter on a DIFFERENT field needs a COMPOSITE index
- A FAILED_PRECONDITION's `create_composite` token base64url-decodes to Firestore's OWN index spec
- Ett värde som fångas för en identitet och läses över ett auth-byte nycklas till identiteten (e-post/uid), aldrig rensas på händelser — och en kapplöpningsrättelse är oprövad tills den körts i riktiga appen (2026-10-05)
- A wrong-path Firestore read is a bug CLASS … Grep the CONSTANT for every reader AND writer (BUT-1724)
- A rule bounding a field's VALUE does not bound a denormalised COPY of it on another collection (BUT-1903)
- Before designing a new attribution field's STORAGE or its erasure, grep every construction site of the thing it attributes (BUT-1832, BUT-1971, 2026-08-30)
- A chunked migration walks by OFFSET; "re-read and ask what is left" is a DIFFERENT algorithm that looks identical (BUT-2046, 2026-09-08)
- Ett NYTT FÄLT på en samling motbevisar daterade UPPRÄKNINGAR av samlingens form i ORÖRDA filer (BUT-2057, 2026-09-11)
- Läs läsarens schema och fönster och grepa VARJE annan läsare av samlingen innan du ansluter (BUT-1952, 2026-09-11)
- En BREDDAD returtyp är oprövad tills den svit som kör den KOMPONERANDE raden finns (BUT-1925, BUT-2027, 2026-09-12)
- `flutter analyze` rapporterar inte fel inne i beroenden: en ändrad pubspec.lock bevisas med ett `flutter test` som importerar paketen (BUT-2315, 2026-10-08)
- En skrivare som ÅTERSKAPAR ett raderat dokument väcker varje hanterare som svalde NOT_FOUND som "lönlöst" — grep efter dem, döm om i samma ändring och trigga dem igen (BUT-1958, 2026-10-09)
- A boundary/heuristic/attribution bug usually has a TWIN CLASS — grep sibling classes by NAME (not path) (BUT-1691, BUT-1697)
- A guard that stops a bulk sync undoing one kind of human decision is evidence you saw the hazard … Name both directions in the same edit (BUT-1856)
- Att KOPPLA UR ett anrop faller hjälparens EGNA dokument … grepa HJÄLPARENS fil, inte bara anroparen (BUT-2060, BUT-2005, 2026-09-10)
- En sanerare som PRÖVAR en sträng och SPARAR en annan har ett hål i avståndet … kör kontrollen på det RETURNERADE värdet efter varje omskrivning (BUT-1819, 2026-09-15)
- En skärpt regel är bara så sann som skrivar-inventeringen: räkna upp skrivare via SKRIVVERBEN i varje fil som nämner samlingen (ADR-0020, 2026-09-14)
- En hårdkodad REGION (eller bucket, plats, prefix) är en handlista ett steg upp … Uppräkna dimensionen som avgör VAR man letar (BUT-2036, 2026-09-10)
- En plattformsflagga som testerna själva sätter testar ingenting: pröva fältet genom omslaget (`.run`) med emulatorns riktiga händelse, och skicka skrivvägens exakta map mot reglerna innan du säger vad den innehåller (BUT-2502, 2026-11-03)
- En samtyckesversion som stämplas om vid varje sparning är inget bevis: när versionen höjs, grepa varje skrivare av fältet och för vidare den tidigare versionen utom vid ny ruta, uppgradering eller uttrycklig förnyelse (BUT-2494, 2026-11-24)
- En handskriven raderingslista mot en UPPRÄKNANDE sond gör en död namnändring till permanent `gdprCompliant: false` (BUT-2040, 2026-09-08)
- En buggklass ingen kod kan hitta (en död namnändring har inga skrivare) stängs genom att lägga jämförelsen i VERKTYGET, inte i en rutin (BUT-2043, 2026-09-08)
- En vakt kan vara bredare än sin raderare genom TIMING … Fråga alltid var raderaren körs i förhållande till sonden. (BUT-2044, 2026-09-08)
- Emulatorn nekar varken en fråga utan index eller 11–20 regeluppslag per fråga (produktionen tillåter 10): ge varje ny listfråga ett fall i `app-list-queries-rules.test.ts` och högst tio författare när regeln slår upp vänskap (BUT-2616, BUT-2617, 2026-12-22)
- Ett behörighetsbevis måste ligga där bara MOTPARTEN kan skriva: fråga vem som kan skriva dokumentet kontrollen läser (BUT-2616, 2026-12-22)
- Innan servern börjar neka: läs vilket id och vilken status varje klient faktiskt skickar, och vem som kan skriva det halvfärdiga läge en reparation litar på (BUT-2623, 2026-12-22)
- En träff i registret bevisar inte hela namnet: döm den mot raden som den skrevs, aldrig mot ett redan kapat namn, och låt en oförklarad rest ge INNEHÅLLER men aldrig FRI; pröva regeln på en ny lista skriven efteråt (BUT-2483, 2026-12-21)
- En kontroll av ett klientvärde returnerar det värde som gäller och anroparen grenar på det, aldrig på råvärdet; nekande servertester skickar även fel typ ("yes", 1, null) (BUT-2644, 2026-12-22)
- Ett sökfält som letar efter varje ord läser "utan X" som "med X": pröva varje fritextfält med ett nekande, en kost och en tid på riktiga recept, och grepa de andra fälten som letar i samma recept (BUT-2628, 2026-12-22)
- En säkerhetsläsning av fri text har fasta former och frågar om resten; hittar granskaren nya formuleringar två varv i rad, byt regeln i stället för att lägga till ord (BUT-2628, 2026-12-22)
- En misslyckad läsning av samtycken är aldrig "tomt": skriv bara det syfte svaret gällde, i en transaktion, och bara när frågan just ställdes, annars ger ett gammalt ja i minnet tillbaka ett samtycke som tagits bort på en annan enhet (BUT-2650, 2026-12-23)
- Ett nytt ord i tolkens ofarliga lista kan göra ett nej bredvid lösare: jämför gammal och ny kod på genererade texter, inte bara testfallen (BUT-2666, 2026-12-24)
- En regel som avgör om mat är fri från något provas med ihopskrivet, särskrivet, bindestreck, böjt och skiljetecken genom riktiga taggningen, inte bara med ett skrivsätt (BUT-2483, 2026-12-24)
- När ett fält får en annan skrivare: lista varje metod som skriver dokumentet helt ur minnet och nämn inte fältet i skrivningen, samma test mot varje väg; `fake_cloud_firestore` slår ihop kartor vid `update` där Firestore byter ut dem (BUT-2682, 2026-12-24)
- En ordlista i en säkerhetsregel (styckdetaljer, mat med tillsatser) hämtas ur registret med ett test som går igenom det, och regeln provas med maten efter "med"/"och"; egna rader och granskare hittar ett ord i taget (BUT-2683, 2026-12-24)
- En Firestore-lyssnare utan `includeMetadataChanges: true` säger aldrig att servern bekräftat ett oförändrat svar, så kod som väntar på `isFromCache == false` startar aldrig; det kostar inga läsningar, och `fake_cloud_firestore` visar inte felet (BUT-2707, 2026-12-26)
- Ett svar som flera appversioner skriver bär version och datatid, och en enda funktion avgör vilket som gäller på varje sparväg; avgör vad en ändring rör genom att räkna om i minnet, inte genom att gissa namn (BUT-2709, 2026-12-26)
- En kaskad som ändrar dokument utan att höja `rev` skriver också vad den tog bort, och varje sparväg läser det; och `allow write` med `request.resource.data` nekar varje `delete`, så pröva ägarens egen borttagning mot emulatorn (BUT-2690, 2026-12-26)
- När veckan får ett nytt slags innehåll: följ det genom sammanslagningens utgångsläge, en nekad Ångra och "gick något förlorat", inte bara huvudvägen; och läs en rätts måltid med `entry.meal`, aldrig `entry.slot`, för förrätt och efterrätt ligger på `ovrigt` (BUT-2546, 2026-12-26)
- Hosting lämnar bort sina headers på en 404 som kommer från en funktion, och emulatorn visar det inte: funktionen sätter dem själv, och felsvaren kontrolleras på den publicerade adressen (BUT-681, 2026-12-27)
- En uppdelning av fri text får aldrig visa mindre än den ouppdelade läsningen: läs texten båda vägarna och lägg till det som bara den gamla gav, i stället för att laga en textform i taget (inklistrad text, 2026-12-27)
- En oklippt mening som behålls som rad får inte ersätta de mätta rader en senare spärr räknar; prova uppdelningen genom hela länkimporten (BUT-2749, 2026-12-27)
- Ett larm som matchar loggtexten exakt hittar aldrig en `logger.error`-rad, för den får ett stackspår i meddelandet: skriv raden med `logger.write` och låt testet läsa det som skrivs ut (BUT-2753, 2026-12-27)
- En läsning som klipper ut en del av en mening måste få frågan "vilken mat i meningen står inte i någon rad?", oavsett hur många mängder den har; prova varje form på varje plats i receptet, också utan lista (BUT-2754, 2026-12-27)
- Jämför före en skrivning mot kopian ändringen byggde på, som följer med från skärmen, aldrig mot delat minne läst i skrivögonblicket: det är redan uppdaterat och godkänner den gamla kopian (PR 2163, 2026-12-27)
- En läsning som ska hellre varna än säga fritt räknar upp det ofarliga ord för ord, utan ändelser och ordantal ("giardiniera" är inget verb), och en vara som inte ska bli rad ("pasta water") får inte stoppa läsningen av grannen (BUT-2771, 2026-12-27)
- En merge-skrivning på ett dokument telefonen aldrig läst lämnar en cachad kopia med bara de skrivna fälten: ett saknat fält betyder "inget valt" först när svaret kom från servern eller bär ett fält bara en hel kopia har (BUT-2817, 2027-01-01)
