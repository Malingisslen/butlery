# Löftesliggare: Lagningsläget

> Löftesliggare (CLAUDE.md regel 12), 2026-12-20. Beslutskedjan: /mnt/project-files/receptvy-kontroll/kedja-import-laga-inlogg.md (ej i repot). Beslut av Malin 2026-12-07 (UX område 4). Uppdatera status i samma PR som ändrar något här; lägg till en rad för varje nytt beslut.

| ID | Löfte | Källa | Status | Bevis/Saknas |
|---|---|---|---|---|
| LA-01 | Layouten är som den var (35/65 liggande, staplad under 600 px) | kedja-import-laga-inlogg.md L19, Malin 2026-12-07 | BYGGT | cooking_mode_flow04_test.dart |
| LA-02 | Timer: ett tryck på tiden i steget startar, pausar, återupptar och rensar timern utan ark; chippen visar klockan; när den går ut hörs och syns det även med arket stängt | kedja-import-laga-inlogg.md L20 (del 20 B), Malin 2026-12-07 21.15 cmsg_01W2hTjjYtozRHb8qudqGNLJXo1nkMnEsC4sTXqZFaiuei, bekräftat på kort 2026-12-20 22.51 ("Tryck startar, långt tryck ändrar tid", cmsg_01W2hTjjYtozRHb8qudqGNLJX6HdnFUXGm6qAyXDU5VVGc) | BYGGT | cooking_mode_view.dart (_onStepTimerTap, _announceExpired), cooking_mode_flow04_test.dart (grupp "the time phrase in a step": start, paus, återuppta, utgång en gång), golden matlagningslage |
| LA-03 | Timer: håll på steget öppnar ett litet ark där tiden ändras med minus och plus innan timern startar | kedja-import-laga-inlogg.md L20 (del 20 A), Malin 2026-12-20 22.51 (arket bara för att ändra tiden före start, via långt tryck) | BYGGT | StepTimerWidget autoStart:false och vald tid före start, step_timer_widget_test.dart, cooking_mode_flow04_test.dart (långt tryck, ändra, starta) |
| LA-04 | Timer: Pausa och Avbryt direkt i remsan över steget | kedja-import-laga-inlogg.md L20 (del 20 C) | BYGGT | ActiveTimersStrip |
| LA-05 | Textstorlek: en liten meny med Liten, Mellan, Stor | kedja-import-laga-inlogg.md L21, Malin 2026-12-07 21.17 | BYGGT | cooking_mode_view.dart, sparas som butlery_cooking_font_scale |
| LA-06 | Klart öppnar Vilka åt?, sedan bekräftelse med Ångra; ingen avslutsdialog | kedja-import-laga-inlogg.md L22, Malin 2026-12-07 21.18 | BYGGT | CookedFinishFlow, cooking_mode_flow04_test.dart (X och bakåt lämnar utan fråga) |
| LA-07 | Lagningsläget minns steget, även när appen stängs | kedja-import-laga-inlogg.md L22 D | BYGGT | CookingStepMemory (SharedPreferences), cooking_step_memory_test.dart, cooking_mode_flow04_test.dart (steget återställs vid öppning); rensas vid Klart och explicit utloggning (local_user_data_registry_test.dart) |
| LA-08 | Receptsidan visar raden "Du var på steg N av M, Fortsätt laga" | kedja-import-laga-inlogg.md L22 D | EJ BYGGT | Minneslogiken finns (LA-07); raden väntar på receptsidans PR med proppen resumeStep + onResume (koordinatorn 2026-12-20) |
| LA-09 | Tomt läge: eget recept utan steg visar Skriv stegen i sidfoten i stället för Börja laga | kedja-import-laga-inlogg.md L23, Malin 2026-12-07 21.19 | BYGGT | RecipeActionBar hasSteps/onWriteSteps, recipe_action_bar_test.dart |
| LA-10 | Tomt läge för andras recept utan steg | kedja-import-laga-inlogg.md L23 | EJ BEVISAT | Beslutet tiger om andras recept; kort till Malin med bilder (laga-23-tomt.png) |
