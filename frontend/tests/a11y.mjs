// Automated accessibility checks with axe-core in a real browser.
// Covers three states: page load, validation errors shown, and 320px reflow (WCAG 1.4.10).
// Automated tools catch roughly a third of WCAG issues - manual keyboard and
// screen reader testing (docs/accessibility.md) is still required.
import { chromium } from "playwright";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { pathToFileURL } from "node:url";
import path from "node:path";

const require = createRequire(import.meta.url);
const axeSource = readFileSync(require.resolve("axe-core/axe.min.js"), "utf8");
const pageUrl = pathToFileURL(path.resolve("index.html")).href;
const tags = ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "best-practice"];

async function audit(page, label) {
  await page.addScriptTag({ content: axeSource });
  const results = await page.evaluate(
    (runTags) => window.axe.run(document, { runOnly: { type: "tag", values: runTags } }),
    tags
  );
  console.log(`[${label}] violations: ${results.violations.length}, passes: ${results.passes.length}`);
  for (const v of results.violations) {
    console.log(`  ✗ ${v.id} (${v.impact}) ${v.help}`);
    v.nodes.forEach((n) => console.log(`      ${n.target.join(" ")}`));
  }
  return results.violations.length;
}

const launchOptions = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
const browser = await chromium.launch(launchOptions);
const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
let failures = 0;
const check = (ok, msg) => { console.log(`  ${ok ? "✓" : "✗"} ${msg}`); if (!ok) failures++; };

await page.goto(pageUrl);
failures += await audit(page, "page load");

await page.keyboard.press("Tab");
check(await page.evaluate(() => document.activeElement.classList.contains("skip-link")),
  "first Tab stop is the skip link");

await page.fill("#dobMonth", "13");
await page.fill("#email", "not-an-email");
await page.click("button[type=submit]");
check(await page.evaluate(() => document.activeElement.id === "error-summary"),
  "error summary receives focus after an invalid submit");
check((await page.title()).startsWith("Error:"), "page title starts with 'Error:'");
check(await page.getAttribute("#firstName", "aria-invalid") === "true", "invalid field has aria-invalid=true");
failures += await audit(page, "errors shown");

await page.click(".error-summary__list a >> nth=0");
check(await page.evaluate(() => document.activeElement.id === "firstName"),
  "error summary link moves focus to its field");

await page.setViewportSize({ width: 320, height: 800 });
await page.goto(pageUrl);
check(await page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth),
  "no horizontal page scroll at 320px (reflow)");
failures += await audit(page, "320px wide");

await browser.close();
console.log(failures === 0 ? "\nAll accessibility checks passed." : `\n${failures} problem(s) found.`);
process.exit(failures === 0 ? 0 : 1);
