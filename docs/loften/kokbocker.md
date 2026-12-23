# Löftesliggare: Kokböcker

> Löftesliggare (CLAUDE.md regel 12), 2026-12-20. Underlag: /mnt/project-files/receptvy-kontroll/kedja-hem-kokbocker.md (ej i repot). Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut.

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| KB-01 | Kokbokshyllan: höga omslag två per rad med namnet på en färgplatta på omslaget (Malin 2026-12-20, "Färgplatta (som nu)"), "Gör en tagg till kokbok" som sista ruta | Malin 2026-12-06 17.21, kort cmsg_01W2hTjjYtozRHb8qudqGNLJFP1aPhWnyaQAMTqTr9fCnt | BYGGT | cookbook_shelf.dart och cookbook_cover.dart |
| KB-02 | Kokbokens sida: omslaget som stor bild överst med namnet på en färgplatta (Malin 2026-12-20, "Färgplatta (som nu)") | Malin 2026-12-06 17.26, kort cmsg_01W2hTjjYtozRHb8qudqGNLJAYPfKomtC5DSQpbsvKGnJJ | BYGGT | CookbookCoverView i cookbook_detail_view.dart (#1548) |
| KB-03 | Kokbokssidan har en metarad ("Sorterad A–Ö · senast ändrad 3 dec") i stället för tre siffror | Malin 2026-12-06 17.26 och 2026-12-20 | BYGGT | cookbookMetaLine i cookbook_detail_view.dart |
| KB-04 | Kokbokens namn står bara på omslaget, inte i toppfältet | Malin 2026-12-20, kort i tråden "Kontrollera vyerna mot redesignplanen" (cmsg_01W2hTjjYtozRHb8qudqGNLJDeGAFk15bQq6ECY792uQod) | BYGGT | ButleryPage.undersida med tom titel i cookbook_detail_view.dart; en skärmläsare får ingen sidtitel, inte kontrollerat om toppfältet drar ihop tom titel visuellt |
| KB-05 | Texten till varje recept syns hel i listan | Malin 2026-12-06 17.26 | BYGGT | ButleryItemRow utan radbegränsning (#1667) |
| KB-06 | Kokbokens omslag är 220 högt | Malin 2026-12-22 23.09, genomgången vy för vy ("Lägre (220)") | BYGGT | `_coverHeight = 220` i cookbook_detail_view.dart; test/widget/cookbooks/cookbook_detail_view_test.dart ("220 dp banner"). |
| KB-07 | Recept utan anteckning visar tid och betyg | Malin 2026-12-22 23.09, genomgången vy för vy ("Visa tid och betyg") | BYGGT | RecipeRowMeta i `_RecipeRow` (cookbook_detail_view.dart): tid och betyg (hushållets, annars eget, annars allmänt); samma testfil. |
| KB-08 | Kokbokens recept ligger i ett vitt kort | Malin 2026-12-22 23.09, genomgången vy för vy ("Stämmer Kokböcker? Ja, så ska det se ut", bilden kok2, och "Vita kort, som Hem") | BYGGT | ButleryRowGroup i cookbook_detail_view.dart |
