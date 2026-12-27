/**
 * The HTML behind an open recipe link (BUT-681). No scripts, and every value
 * goes through [esc]. The look is the sketch Malin approved 2026-12-26; its
 * styles are `hosting/web/recept.css`, served by the same site.
 */

import { IngredientRow, RecipeLinkView, Section } from "./recipe-link-view";
import { linkPhotoUrl, linkUrl } from "./recipe-link-store";

const SITE = "https://butlery.se";
/** Opens the app when it is installed. */
const APP_LINK = "https://app.butlery.se/s/";
const PRIVACY = "https://legal.butlery.se/privacy-sv.html";
const REPORT_TO = "support@butlery.se";

export function esc(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function page(title: string, head: string, body: string): string {
  return `<!DOCTYPE html>
<html lang="sv">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<meta name="referrer" content="no-referrer">
<meta name="format-detection" content="telephone=no">
<title>${title}</title>
<link rel="icon" type="image/png" href="/favicon.png">
<link rel="stylesheet" href="/recept.css">
${head}</head>
<body>
${body}
</body>
</html>
`;
}

function message(title: string, text: string): string {
  return page(
    `${title} – Butlery`,
    "",
    `<main class="empty">
<svg viewBox="0 0 24 24" aria-hidden="true"><g fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.75"><path d="M9.5 12h5"/><path d="M10 8.3H8.8a3.7 3.7 0 0 0 0 7.4H10"/><path d="M14 8.3h1.2a3.7 3.7 0 0 1 0 7.4H14"/></g></svg>
<h1>${title}</h1>
<p>${text}</p>
</main>`,
  );
}

/** One page for every link that shows nothing, so it never tells why. */
export const NOT_FOUND_HTML = message("Här finns inget recept", "Länken kan ha stängts av.");

export const FAILED_HTML = message(
  "Receptet kunde inte visas",
  "Försök igen om en stund.",
);

function ingredientHtml(row: IngredientRow): string {
  const amount = row.amount ? `<b>${esc(row.amount)}</b> ` : "";
  return `<li>${amount}<span>${esc(row.rest)}</span></li>`;
}

function headingHtml(heading: string): string {
  return heading ? `<h3>${esc(heading)}</h3>\n` : "";
}

function ingredientsHtml(list: Section<IngredientRow>[]): string {
  if (list.length === 0) return "";
  const cards = list.map(
    (s) =>
      `${headingHtml(s.heading)}<ul class="card ings" role="list">${s.rows.map(ingredientHtml).join("")}</ul>`,
  );
  return `<h2>Ingredienser</h2>\n${cards.join("\n")}\n`;
}

function stepsHtml(list: Section<string>[]): string {
  if (list.length === 0) return "";
  let number = 0;
  const cards = list.map((s) => {
    const rows = s.rows.map((step) => `<li><b>${++number}</b><span>${esc(step)}</span></li>`);
    return `${headingHtml(s.heading)}<ol class="card steps" role="list">${rows.join("")}</ol>`;
  });
  return `<h2>Gör så här</h2>\n${cards.join("\n")}\n`;
}

function sourceHtml(source: RecipeLinkView["source"]): string {
  if (!source) return "";
  const text = `Från ${esc(source.site)}`;
  return source.url
    ? `<p class="src"><a href="${esc(source.url)}" rel="nofollow ugc noopener noreferrer">${text}</a></p>\n`
    : `<p class="src">${text}</p>\n`;
}

function reportLink(url: string): string {
  const subject = encodeURIComponent("Anmälan av ett recept");
  const body = encodeURIComponent(`${url}\n\nBeskriv vad som är fel med receptet:\n`);
  return `mailto:${REPORT_TO}?subject=${subject}&body=${body}`;
}

export function recipeLinkHtml(view: RecipeLinkView, code: string, hasPhoto: boolean): string {
  const url = linkUrl(code);
  const title = esc(view.title);
  const facts = esc(view.facts.join(" · "));
  const image = hasPhoto ? linkPhotoUrl(code) : `${SITE}/delat-recept.png`;
  const head = `<meta property="og:type" content="article">
<meta property="og:locale" content="sv_SE">
<meta property="og:site_name" content="Butlery">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${facts || "Ett recept från Butlery"}">
<meta property="og:url" content="${url}">
<meta property="og:image" content="${image}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta name="twitter:card" content="summary_large_image">
`;
  const photo = hasPhoto ? `<img src="/r/${code}/bild" alt="" width="1200" height="630">` : "";
  const missing = view.missingParts
    .map((name) => `<p class="missing">Receptet på ”${esc(name)}” saknas här.</p>\n`)
    .join("");
  const body = `<main>
<header class="hero${hasPhoto ? " photo" : ""}">${photo}<h1>${title}</h1></header>
<div class="body">
${facts ? `<p class="facts">${facts}</p>\n` : ""}${sourceHtml(view.source)}${missing}${ingredientsHtml(view.ingredients)}${stepsHtml(view.steps)}<p class="links"><a href="${reportLink(url)}">Anmäl</a><a href="${PRIVACY}">Integritetspolicy</a></p>
</div>
</main>
<div class="foot"><a class="btn" href="${APP_LINK}${code}">Spara i Butlery</a></div>`;
  return page(`${title} – Butlery`, head, body);
}
