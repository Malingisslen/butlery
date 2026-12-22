# BUT-2643 + BUT-2642: delning av listor och recept

## Orsak
- BUT-2643: `convertPersonalToCollaborative` kopierar listan till en delad lista, bekräftar raderna på servern
  och tar bort originalet. `deleteList` nollar aktiv lista och inget väljer den nya, så Inköp visar tomläget och
  listväljaren går inte att öppna. Innehållet finns kvar i den delade listan och kommer fram efter omstart.
- Samma fel: ta bort eller lämna den öppna listan, göra delad till egen, och när ägaren tar bort en delad lista.
- BUT-2642: "Du redigerar tillsammans" visas för ägaren så fort en delning finns. `firestore.rules` låter bara
  ägaren skriva receptet, så texten är aldrig sann. Acceptera gör en ny kopia vid varje tryck.

## Steg
- [x] `list_lifecycle_operations.dart`: den nya listan öppnas i stället för originalet, åt båda håll, före borttaget.
- [x] `shopping_list_management_module.dart`: ta bort/lämna öppen lista öppnar första kvarvarande (som vid start).
- [x] `unified_shopping_service.dart`: koppla in; en delad lista som försvinner ur strömmen ger samma val.
- [x] `recipe_form_collab_banners.dart`: ta bort den osanna bannern, "Delat" i toppraden står kvar.
- [x] `social_recipe_coordinator.dart` + `shared_recipe_viewmodel.dart`: en delning ger högst en kopia per session
  så länge kopian finns.
- [x] `shopping_household_list_module.dart`: hushållslistan som försvinner ger samma val.
- [x] Bannerns två texter och `CollaborativeIndicators.collaborativeBanner` borttagna, inga anropare kvar.
- Malin 2026-12-22 ("Bygg den nu"): Realtidsdelning för recept blir en riktig inbjudan. Eget bygge, egen plan och PR.

## Kontroll
- [x] Enhetstester för varje steg, även med riktig listmodul (inte bara mockar).
- [ ] analyze, granskare enligt grinden, check_before_push.

## För Malin
Din lista raderades inte, appen slutade bara visa den. Nu öppnas den delade listan direkt. Receptet säger inte
längre att ni redigerar tillsammans, och samma delning ger inte dubbla kopior.
