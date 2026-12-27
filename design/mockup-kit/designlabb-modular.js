'use strict';
// Keeps the hand-off to the app modular: every change is sorted by how far it reaches, so a
// one-off never turns into a hard-coded value inside a single view.

const MODULAR_RULE = 'Delade ändringar förs in som token eller i den delade komponenten, aldrig i en enskild vy. Enstaka ändringar (en enda del, en enda vy, flyttade eller fritt flyttade delar) hårdkodas inte i vyn: fråga Malin om de ska bli en ny variant av komponenten, ändra layouten i vyns egen struktur eller hoppas över.';

// BEGIN GENERATED COMPONENT_MAP (tools/mockup_kit.dart, from design/component-registry.json)
// Kit class -> the Flutter module that draws it. A class that is missing here has no known module.
const COMPONENT_MAP = {
  'b-btn': ['FormButton', 'lib/widgets/common/buttons/hero_button.dart'],
  'b-iconbtn': ['AppIconButton', 'lib/widgets/common/buttons/app_icon_button.dart'],
  'b-chip': ['ButleryFilterChip / ButleryActionChip / ChipPressShell', 'lib/widgets/common/chips/'],
  'b-row': ['ButleryListRow', 'lib/widgets/common/list/butlery_list.dart'],
  'b-section': ['ButleryListSection / ButleryRowGroup / ButleryFullBleed', 'lib/widgets/common/list/butlery_list.dart'],
  'b-card': ['StyledCard', 'lib/widgets/common/cards/styled_card.dart'],
  'b-empty': ['EmptyNoticeCard', 'lib/widgets/common/cards/empty_notice_card.dart'],
  'b-input': ['StyledInput', 'lib/widgets/common/input/styled_input.dart'],
  'b-field': ['ButleryRowField', 'lib/widgets/common/input/butlery_row_field.dart'],
  'b-field-error': ['FieldErrorLine', 'lib/widgets/common/input/field_error_line.dart'],
  'b-checkbox': ['ButleryCheckbox', 'lib/widgets/common/input/butlery_checkbox.dart'],
  'b-switch': ['ButlerySwitch', 'lib/widgets/common/input/butlery_switch.dart'],
  'b-stepper': ['PortionScaler / BoxedStepper / BatchStepper / BatchScaler', 'lib/widgets/common/input/'],
  'b-dialog': ['ButleryDialog / ButleryAlertDialog', 'lib/widgets/common/dialogs/'],
  'b-sheet': ['ButlerySheetHeader / ButleryAddSheet', 'lib/widgets/common/sheets/'],
  'b-topbar-root': ['ButleryTopBar / ButleryProgressRule', 'lib/widgets/common/butlery_top_bar.dart'],
  'b-topbar-sub': ['ButleryTopBar / ButleryBackButton', 'lib/widgets/common/butlery_top_bar.dart'],
  'b-bottomnav': ['ButleryBottomNavigation', 'lib/widgets/common/navigation/butlery_bottom_navigation.dart'],
  'b-avatar': ['AvatarCircle', 'lib/widgets/common/avatar_circle.dart'],
  'b-pill': ['UnifiedBadge / ButleryBetygPill', 'lib/widgets/common/badges/unified_badge.dart'],
  'b-hairline-tile': ['HairlineTile', 'lib/widgets/common/list/hairline_tile.dart'],
  'b-chip-choice': ['ChoiceOption', 'lib/widgets/common/buttons/choice_option.dart'],
  'b-card-surface': ['ButleryCardSurface / ButlerySheetCard / ButlerySheetListCard / ButleryPickListCard / ButleryPickRow', 'lib/widgets/common/'],
  'b-inkbox': ['ButleryInkBox', 'lib/widgets/common/surfaces/butlery_ink_box.dart'],
  'b-btn-provider': ['ProviderButton', 'lib/widgets/common/brand/provider_button.dart'],
  'b-snackbar-action': ['InkSnackBarAction', 'lib/widgets/common/feedback/ink_snack_bar_action.dart'],
  'b-topbar-select': ['ButleryTopBar', 'lib/widgets/common/butlery_top_bar.dart'],
  'b-stepper-toggle': ['PortionScaler', 'lib/widgets/common/input/portion_scaler.dart'],
  'b-own-weeks': ['OwnWeeksSection', 'lib/widgets/common/menu_persistence/own_weeks_section.dart'],
  'b-saved-menus-head': ['SavedMenusSheetHeader', 'lib/widgets/common/menu_persistence/saved_menus_sheet_header.dart'],
  'b-dim-while-selecting': ['DimWhileSelecting', 'lib/widgets/common/layout/dim_while_selecting.dart'],
  'b-search-note': ['SearchNoteRow', 'lib/widgets/common/search_note_row.dart'],
  'b-sheet-notice': ['SheetNoticeHost', 'lib/widgets/common/sheets/sheet_notice.dart'],
};
// END GENERATED COMPONENT_MAP
function moduleOf(sel) {
  const m = /\.(b-[a-z0-9-]+)/.exec(sel);
  if (!m) return null;
  return { cls: m[1], mod: COMPONENT_MAP[m[1]] || null };
}

function modularScope(p) {
  if (p.sel.startsWith('[data-lab-id')) return 'enstaka';
  if (p.view != null) return 'envy';
  return 'delad';
}
function modularParts(st) {
  const groups = { delad: [], envy: [], enstaka: [], nyModul: [] };
  for (const [key, p] of Object.entries(st.parts)) {
    if (!Object.keys(p.props).length) continue;
    const namn = st.nyModul?.[key];
    if (namn && modularScope(p) !== 'delad') groups.nyModul.push({ p, namn });
    else groups[modularScope(p)].push(p);
  }
  return groups;
}
function modularitySummary(st, out) {
  const g = modularParts(st);
  const moved = (st.moves?.length || 0) + freeGroups(Object.values(st.free || {})).length;
  const shared = g.delad.map(p => ({ p, m: moduleOf(p.sel) })).filter(x => x.m);
  const delade = shared.filter(x => x.m.mod).map(x => `${x.p.sel} -> ${x.m.mod[0]} (${x.m.mod[1]})`);
  const utanModul = shared.filter(x => !x.m.mod).map(x => x.p.sel);
  if (delade.length) (out.modularitet ||= {}).delade = delade;
  if (utanModul.length) (out.modularitet ||= {}).utanKandModul = utanModul;
  if (g.nyModul.length) {
    (out.modularitet ||= {}).nyModul = g.nyModul.map(({ p, namn }) => ({
      namn, kitKlass: moduleOf(p.sel)?.cls ?? null, vy: p.view ?? null, selektor: p.sel,
    }));
  }
  if (!g.envy.length && !g.enstaka.length && !moved) return;
  out.modularitet = {
    ...out.modularitet,
    regel: MODULAR_RULE,
    kraverBeslut: [
      ...g.enstaka.map(p => `enstaka del ${p.sel}`),
      ...g.envy.map(p => `bara i en vy: ${p.sel}`),
      ...(moved ? [`${moved} flyttade delar`] : []),
    ],
  };
}
// Only one request row is open at a time; it is view state, not part of the saved lab state.
let modOpenKey = null;
function modularMakeButton(key) {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = 'ghost mod-make';
  b.textContent = 'Gör till egen modul';
  b.onclick = () => { modOpenKey = modOpenKey === key ? null : key; renderModular(); };
  return b;
}
function modularRequestRow(key) {
  const row = document.createElement('div');
  row.className = 'mod-new';
  const label = document.createElement('span');
  label.textContent = 'Skapar en ny modul i exporten:';
  const input = document.createElement('input');
  input.type = 'text';
  input.setAttribute('aria-label', 'Namn på modulen');
  const ok = document.createElement('button');
  ok.type = 'button';
  ok.textContent = 'Skapa';
  const create = () => {
    const namn = input.value.trim();
    if (!namn) { input.focus(); return; }
    (state.nyModul ||= {})[key] = namn;
    modOpenKey = null;
    render();
    scheduleSnapshot();
  };
  ok.onclick = create;
  input.onkeydown = e => { if (e.key === 'Enter') create(); };
  row.append(label, input, ok);
  return row;
}
function renderModular() {
  const box = document.getElementById('modular');
  if (!box) return;
  const g = modularParts(state);
  const moved = (state.moves?.length || 0) + freeGroups(Object.values(state.free || {})).length;
  const keyOf = p => Object.keys(state.parts).find(k => state.parts[k] === p);
  const rows = [];
  const add = (tone, text, p) => rows.push([tone, text, p && keyOf(p)]);
  if (g.delad.length) add('ok', `${g.delad.length} ändringar gäller alla likadana delar. De förs in i den delade komponenten eller som token.`);
  for (const p of g.delad) {
    const m = moduleOf(p.sel);
    if (m?.mod) add('ok', `${m.cls} hör till ${m.mod[0]}.`);
    else if (m) add('warn', `${m.cls} har ingen känd modul i appen. Det kan kräva en ny modul; Claude frågar dig först.`);
  }
  for (const { namn } of g.nyModul) add('ok', `ny modul: ${namn}`);
  for (const p of g.envy) add('warn', `1 gäller bara en vy. Claude frågar dig om de ska bli en variant av komponenten.`, p);
  for (const p of g.enstaka) add('warn', `1 gäller bara en enda del. Claude frågar dig innan något hårdkodas.`, p);
  if (moved) add('warn', `${moved} flyttade delar ändrar layouten i en vy, inte komponenten.`);
  box.textContent = '';
  if (!rows.length) {
    const p = document.createElement('p');
    p.className = 'hint';
    p.textContent = 'Alla dina ändringar gäller hela appen eller en delad komponent. Inget enstaka som kan skapa avvikelser.';
    box.append(p);
    return;
  }
  for (const [tone, text, key] of rows) {
    const p = document.createElement('p');
    p.className = `hint mod-${tone}`;
    p.textContent = text;
    box.append(p);
    if (!key) continue;
    const sel = document.createElement('div');
    sel.className = 'mod-sel';
    const code = document.createElement('code');
    code.textContent = state.parts[key].sel;
    sel.append(code, modularMakeButton(key));
    box.append(sel);
    if (modOpenKey === key) box.append(modularRequestRow(key));
  }
  const rule = document.createElement('p');
  rule.className = 'hint';
  rule.textContent = 'Ingenting enstaka hårdkodas i appen utan ditt ja. Det som gäller flera likadana delar går via den delade komponenten.';
  box.append(rule);
}

// Travels with every request to Claude, so the build rule does not depend on anyone remembering it.
const HANDOFF_RULE = [
  'Bilderna är sanningen. Begäran bär en bild av varje skärm som labbet visade när den skickades: dokumenten shots/<begärans id>-<skärm>-<ljust|mörkt> (fältet image är en JPEG som data-URL, fältet shots i begäran listar dem). Läs dem först, bifoga dem till Malin i tråden och bygg pixel för pixel mot dem, mätt med design/tools/lab-golden-compare.mjs. Siffrorna i begäran är kontroll, aldrig källa; texten ovan är Malins egna ord om vad som är medvetet.',
  'Reglerna för hur en labbexport byggs och lämnas tillbaka står i projektinstruktionerna under Labbexport.',
].join(' ');
