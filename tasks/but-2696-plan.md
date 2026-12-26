# BUT-2696: surfplattan tappar "Klart" när man vrider

**Orsak:** `DetailPaneHost` rev högra sidans navigator i stående läge. Allt som väntade där
(lagning, ark, formulär) förlorade sin sida.

**Rättning:** högra sidan man arbetar i lever kvar och tar hela bredden i stående, med bakåtpil
till listan. Det orörda förslaget (första receptet) visar listan som förut.

**Prov:** `detail_pane_host_test.dart`, `recipe_detail_detail_pane_test.dart`,
`main_shell_tabs_test.dart`, och webbappen mot emulator.

**Till Malin:** vrider du surfplattan medan du lagar räknas "Klart" nu, och det du hade öppet
till höger stannar öppet.
