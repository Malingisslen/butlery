'use strict';
// Written by design/tools/lab-golden-nudge.mjs; do not edit by hand. Offsets in px, by screen name and by the part's
// position in querySelectorAll(NUDGE_PARTS) of that screen: where the app's golden draws the part against the lab's markup.
const NUDGE_PARTS = 'svg.i, .b-chip, .b-btn, .b-iconbtn, .b-count, .tile, .b-avatar, .b-checkbox, .b-input, .b-band, .mr-card, .b-stepper button';
const NUDGES = {"mina_recept":{"2":[-2,3],"9":[-7,-7],"11":[-4,3],"26":[-13,4]},"mina_recept_lista":{"2":[-2,3],"4":[-3,-7],"9":[-7,-7],"11":[-4,3]},"receptdetalj_fullt":{"34":[0,-6]},"matlagningslage":{"1":[-1,0],"4":[-1,0],"6":[-3,0],"7":[1,2],"8":[0,2],"13":[0,-1]},"inloggning":{"2":[3,-1]},"mer":{"7":[4,0]},"skafferi":{"3":[7,0]},"vantar_pa_synk":{"2":[0,4]}};
