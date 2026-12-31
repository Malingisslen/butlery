# Designbeslut i de fyra vågorna

Underlag till *Hitta designglidning i alla vyer* och fredagsrapporten. Sammanställt den 31 december 2026 inför version 0.12.0. De elva besluten nedan kommer från avsnitt 6 i överlämningen den 30 december. De första tio gäller den första vågen. Det elfte gäller appstarten i våg tre.

## Inloggning och introduktion · BUT-2782

1. **Fel vid inloggning.** När Google-inloggning eller tillträde till testgruppen nekas visas en enda `StateWidget.error` ovanför `SocialSignInButtons` i `AuthView`. Vi valde bort en ny banner och dubbla meddelanden när formuläret visas. Beskedet ska finnas intill knapparna i båda lägena.
2. **Bekräfta födelseåret.** Nästa öppnar den gemensamma bekräftelserutan med frågan ”Stämmer födelseåret {year}?” innan åldersspärren kan visas. Att reagera på den fjärde siffran skulle kunna förbruka en inbjudan eller påbörja kontoradering vid ett skrivfel. Den befintliga vyn för för unga användare behålls (L-23).
3. **Gästingång.** Inställningen `enable_guest_entry` är avstängd som förval i testgruppen. Att ta bort knappen helt skulle försvåra en öppen lansering. Bildtestet för den öppna starten (L-01) behåller därför gästingången via `start::DEFAULT`.
4. **Import under introduktionen.** I steg fyra kan `AppRouter` öppna `photoImport`, `importFromArchive` och `manualEntry`. Ett generellt stopp för alla andra vägar än introduktionen skulle hindra användaren från att slutföra importen. Externa länkar och delningar förblir spärrade tills ålder och villkor är klara.

## Allergier och matlagning · BUT-2785

5. **Gemensam höjd för besked.** `GuestNeedsNotice` och `CookingHouseholdAllergenNotice` delar en rullbar yta på högst en fjärdedel av skärmen i `CookingGuestNeeds`. Två separata band kunde ta halva höjden vid 740 × 360 och dubbel textstorlek.
6. **Varning utan namn.** Beskedet anger hushållets allergier eller att kontroll saknas. Det använder samma kantiga yta, fet liten text och symboler för varning eller osäkerhet som gästbeskedet. En färgad rund etikett skulle bryta mönstret. Att visa namn skulle röja vem uppgiften gäller. Se H-57, H-82 och V-51.
7. **Plats för receptsteget.** `SwipeHintBanner` döljs när hushållets allergibesked visas, precis som vid gästbesked. Att visa båda samtidigt skulle tränga undan instruktionen.
8. **Val i stegpåminnelser.** `ShownSwaps.all` tar med val enbart när stegpåminnelserna ber om det med `includeChoices: true`. Ett generellt påslag skulle dubblera kalenderns anteckning och få val att framstå som byten som kan tas bort i `AdaptRecipeSheet`.

## Måltidstyp i taggar · BUT-2793

9. **Samma komponenter som i övriga appen.** Måltidstyp i `TagEditorSheet` använder `SectionHeading`, `ButlerySheetCard(margin: false)` och `ButleryChoiceChip` i en radbrytande `Wrap` med `space8` åt båda håll. Egna stilar för kort och val valdes bort för att följa U-08, U-13 och U-05. Fyra bildtester kontrollerar utseendet.
10. **Bevara egna måltidstyper.** En äldre fritext som saknas i `MealTypes.all` visas som första val. Om den automatiskt ersattes av ”Middag” skulle användaren kunna ändra receptet av misstag bara genom att öppna taggarna.

## Appstart och hushåll · BUT-2801

11. **Första menyn ska använda rätt hushåll.** Det valfria gränssnittet `HasFactoryTypes` stöder kontrollen av registrerade tjänster. `HouseholdService.ensureFriendsReady()` gör hushållet tillgängligt när det behövs. Ett nytt obligatoriskt krav på alla `DIModule` skulle ge onödiga följdändringar. Att läsa vänner innan tjänsten är redo kan få ett befintligt hushåll att framstå som tomt.

## Övriga beslut och språkliga riktlinjer

| Område | Underlag med val, alternativ och skäl |
| --- | --- |
| Första middagarna, import, kalender och familj | [BUT-2783](2026-12-30-designval-but-2783.md) |
| Funktioner i testgruppen och vägen vidare när video saknas | [BUT-2784](2026-12-30-designval-but-2784.md) |
| Veckolista, recept och skafferi | [BUT-2802](2026-12-30-designval-but-2802.md) |
| Receptimport | [BUT-2797](2026-12-30-designval-but-2797.md) |
| Integritet och tidigare samtycken | [BUT-2790](2026-12-30-designval-but-2790.md) |
| Ordval och inloggning | [BUT-2791](2026-12-30-designval-but-2791.md) och [språkguiden](../design/butler-voice-guide.md) |

## Nyheter i 0.12.0

De tre godkända texterna om första veckan, import och inköpsmängder använder den befintliga nyhetsvyn på svenska och engelska. Länkarna går till veckomenyn och inköpslistan. Texten om import står för sig själv eftersom importen har flera ingångar. Vi behåller den befintliga gränsen på fem nyheter även när någon uppdaterar från en äldre version.
