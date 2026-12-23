'use strict';
// Written by design/tools/lab-golden-nudge.mjs; do not edit by hand. Offsets in px, by screen name and by the part's
// position in querySelectorAll(NUDGE_PARTS) of that screen: where the app's golden draws the part against the lab's markup.
const NUDGE_PARTS = 'svg.i, .b-chip, .b-btn, .b-iconbtn, .b-count, .tile, .b-avatar, .b-checkbox, .b-input, .b-band, .mr-card, .b-stepper button';
const NUDGES = {"receptdetalj_fullt":{"7":[0,-1],"8":[2,-1],"9":[0,-1],"39":[0,-6]},"matlagningslage":{"1":[4,0],"6":[-3,1],"7":[1,0],"8":[2,0]},"inloggning":{"2":[3,0]},"mer":{"7":[4,0],"10":[1,0]},"inkopslista":{"5":[0,2],"7":[0,2],"9":[0,2],"11":[0,2]},"veckomeny":{"2":[-3,0],"6":[1,1],"7":[1,1],"8":[1,1],"9":[1,1],"10":[1,1],"11":[1,1],"12":[1,3],"13":[1,3],"14":[1,2],"15":[1,2],"16":[1,2],"17":[1,2],"18":[1,2],"19":[1,2],"21":[-2,2]},"veckogenerering_6s":{"2":[-3,0],"3":[-7,0]},"vantar_pa_synk":{"9":[0,-6]},"recepteditor":{"8":[3,0],"10":[2,0]}};
