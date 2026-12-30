# Fyra frågor till jurist inför öppen lansering

Underlag för Butlery den 30 december 2026 · BUT-2790 · Granskning återstår

Vi behöver ett skriftligt ställningstagande för varje användning nedan. Ange vilka ändringar som behövs i funktion, information och lagring före öppen lansering. Underlaget samlar frågorna i befintliga ärenden. Det innebär inget juridiskt godkännande.

## 1. Matbehov vid en bjudning

Värden kan välja exempelvis nötfritt för en middag. Vi sparar valet på dagen i `partyNeeds`. Det finns ingen hänvisning till en viss gäst. Om en enda gäst är bjuden kan andra ändå förstå vem uppgiften gäller. Hushållets vecka syns för alla medlemmar, även minderåriga och nytillkomna. Behovet följer inte med vid delning av menyn. Efter dagen slutar appen använda valet och servern rensar det inom en vecka. Rätterna och antalet gäster kan ligga kvar längre.

**Fråga**  
När innebär valet en hälsouppgift om en identifierbar gäst? Bedöm rättslig grund, eventuell tillämplig bestämmelse i artikel 9 och information till den som saknar konto. Behöver vi begränsa åtkomst eller lagring redan när värden gör valet?

Se [BUT-2780](https://linear.app/butlery/issue/BUT-2780) och avsnittet om bjudningar i [integritetspolicyn](../../assets/legal/privacy_policy_sv.md).

## 2. Att dela allergier vid 15–17 års ålder

Med ett eget konto kan en tonåring ge uttryckligt samtycke till delning i hushållet. Den tredje versionen av texten, `v3`, omfattar att namn och allergier visas tillsammans. Även yngre medlemmar med konto och personer som ansluter senare kan se dem. Ett återkallande tar bort delningsposten. Kontrollera också vad som kan utläsas av redan valda rätter och byten.

**Fråga**  
Kan en 15–17-åring själv ge ett giltigt och frivilligt samtycke till just den här behandlingen? Bedöm förståelse, familjens inflytande och behov av ny information eller förnyat samtycke när någon går med. Ange när vårdnadshavares medverkan krävs. Bedöm detta separat från Butlerys egen åldersgräns för konto.

Se [konsekvensbedömningen och texterna i bilaga A](dpia-household-allergen-sharing.md) och policyn §5.2.

## 3. Återkommande behov på gruppens fasta dagar

En administratör kan välja allergener att undvika i en återkommande måltid. Listan med valda allergener ligger i `fixedDays.*.need`. Gruppen kan se regeln. Den saknar personkoppling men kan peka ut en person i en liten grupp. Regeln kan pausas och ligga kvar tills den tas bort eller gruppen raderas. Den ingår i exporten.

**Fråga**  
När behöver vi behandla även det här som en känslig personuppgift? Bedöm om administratören kan göra valet, hur vi ska informera berörda och om vi behöver omprövning, gallring eller begränsad export vid ändrat medlemskap.

Se [datamodellen](../../lib/models/menu/recurring_day_rule.dart) och policyn §§3 och 8.

## 4. Sparad text från en receptsida

Importören kan jämföra receptet med texten från sidan. Texten kan innehålla andras namn, personliga berättelser och upphovsrättsligt skyddade formuleringar. Den egna kopian kan tas bort separat. Den finns kvar om receptet ligger i papperskorgen och tas bort vid permanent radering. Detta är en annan behandling än de kortlivade proverna för att förbättra receptläsningen.

**Fråga**  
Håller intresseavvägningen för lagring av den här mängden text och under den här tiden? Bedöm upphovsrätt, villkor för källsidor, uppgifter om tredje person och hantering av invändningar. Räcker ett kort utdrag för ändamålet, och behöver lagringen bli ett aktivt val?

Se [BUT-2575](https://linear.app/butlery/issue/BUT-2575) och policyn §§3.3 och 8.

## Dokumentera svaren

Spara bedömning, datum, ansvarig, eventuella villkor och hänvisning till verifierad ändring vid respektive fråga. Kontrollera därefter båda språkversionerna och berörda samtyckestexter mot beslutet.

Rättskällor för granskningen är [dataskyddsförordningen hos IMY](https://www.imy.se/verksamhet/dataskydd/det-har-galler-enligt-gdpr/introduktion-till-gdpr/dataskyddsforordningen-i-fulltext/) och [dataskyddslagen, 2 kap. 4 §](https://www.riksdagen.se/sv/dokument-och-lagar/dokument/svensk-forfattningssamling/lag-2018218-med-kompletterande-bestammelser_sfs-2018-218/).
