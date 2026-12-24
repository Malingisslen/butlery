# Ja till "vill se ditt recept" skickar en kopia (BUT-2660)

Malins kort 2026-12-24 "Vad ska hända när någon säger ja till 'vill se ditt recept'?": "Skicka en
kopia". Dessutom policytexten hon godkände samma dag ("Godkänn"), version 1.71.

## Ändring
1. `recipe_share_request_module.dart`, `acceptRecipeShareRequest`: när
   `SocialRecipeCoordinator.copies` finns (samma villkor som "Dela en kopia") skickas en kopia till den
   som frågade, och originalet öppnas inte. Annars exakt som i dag. Ingen reserv till läsrätt om kopian
   inte går fram.
2. Förfrågan blir accepterad bara när servern svarar att kopian nådde personen. Ett nytt försök är
   ofarligt: kopians id är detsamma, så ingen får två notiser.
3. `assets/legal/privacy_policy_{sv,en}.md`: ändringarna i `policytext-del13.md`, tecken för tecken.

Ingen serverändring. `shareRecipeCopies` når bara vänner åt båda håll när en person är utpekad. Appen
låter bara vänner fråga (flödet visar vänners händelser). Den som slutat vara vän, eller blockerat,
får ingen kopia, och förfrågan ligger kvar tills den går ut efter 7 dagar.

## Villkor (routern: single, Legal Counsel)
- Policytexten är den godkända, utan egna omskrivningar, och stämmer med koden efter ändringen.
- Ägaren får aldrig veta varför en kopia inte gick fram.

## Verifiering
Tester: på = kopia och ingen läsrätt, når ingen/serverfel/grova ord = förfrågan kvar, misslyckad
statusskrivning går att försöka om, av = som i dag. `legal_sv_style_test.dart`, testerna för
juridikvyerna, `node tools/check_loften.mjs`, `flutter analyze`.

## Ångra
Återställ ändringen. Ingen sparad data ändras. En skickad kopia ligger kvar som andra kopior.

## För Malin
När du trycker "Dela med Mia" får Mia en egen kopia av receptet, som hon får en notis om. Hon kan
aldrig läsa ditt original eller det du ändrar senare. Det gäller först när inbjudningarna slås på;
till dess fungerar allt som i dag.
