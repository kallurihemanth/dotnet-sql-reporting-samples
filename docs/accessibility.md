# Accessibility – WCAG 2.1 AA notes and test log

Applies to `frontend/` (form + results table) and `ssrs/EnrollmentSummary.rdl`.

## How the requirements are met

| WCAG 2.1 criterion | How it's handled |
|---|---|
| 1.1.1 Non-text content | Decorative status icons (✓ ⏳ ✕) are `aria-hidden`; the status word is real text. Em-dashes in the table have hidden text ("Not yet decided"). |
| 1.3.1 Info and relationships | Every input has a `<label for>`. Date of birth and program checkboxes are grouped with `<fieldset>`/`<legend>`. The table has `<caption>`, `scope="col"` and `scope="row"`. Landmarks: `header`, `nav`, `main`, `footer`. |
| 1.3.5 Identify input purpose | `autocomplete` on name, birthday and email fields. |
| 1.4.1 Use of color | Errors have an "Error:" text prefix and a thicker border, not just red. Links are underlined. Status badges use text and icon shape. |
| 1.4.3 / 1.4.11 Contrast | Text colors are 6.6:1 or higher (see `_variables.scss`). Form borders are 5.3:1. Focus ring is yellow with a dark outer ring so it shows on light and dark backgrounds. |
| 1.4.4 Resize text / 1.4.10 Reflow | `rem`/`em` units only. No horizontal page scrolling at 320px; the table scrolls inside its own focusable region. |
| 1.4.12 Text spacing | Line-height 1.5, no fixed heights on text containers. |
| 2.1.1 Keyboard | Native controls only. No custom widgets, so everything works with Tab, Space and Enter. |
| 2.4.1 Bypass blocks | "Skip to main content" link is the first Tab stop. |
| 2.4.2 Page titled | Title changes to "Error: …" when the form has errors. |
| 2.4.3 Focus order | DOM order matches visual order. No positive `tabindex`. |
| 2.4.7 Focus visible | `:focus-visible` ring on every interactive element. Forced-colors mode uses the system Highlight color. |
| 3.3.1 / 3.3.3 Error identification and suggestion | Error summary at the top gets focus and is announced (`role="alert"`). Each item links to its field. Inline messages say how to fix the problem ("for example 04 12 1985"). |
| 3.3.2 Labels or instructions | Required fields are marked, with screen-reader text explaining the asterisk. Hints are tied to inputs with `aria-describedby`. |
| 4.1.2 Name, role, value | `aria-invalid="true"` on fields with errors. `aria-required` on required fields. |
| 4.1.3 Status messages | Success message is in a `role="status"` polite live region, so it's announced without moving focus. |

### SSRS report

- Report title and a parameter summary line sit at the top so a screen reader hears context first.
- Header cells have tooltips explaining calculated columns (Approval %, Monthly Benefit).
- Header row repeats on every page.
- Navy header with white text and light-blue group rows, all above 4.5:1 contrast.
- The region drill-down toggle has a tooltip describing what it does.
- Export to accessible PDF or Excel for screen-reader users: Excel keeps the table structure.

## Automated testing

`cd frontend && npm install && npm run test:a11y`

Runs axe-core (WCAG 2.0/2.1 A + AA + best-practice rules) in Chromium in three states. It also checks skip-link order, error-summary focus, `aria-invalid`, the page title change and 320px reflow. CI fails the build on any violation.

Last run:

```
[page load]    violations: 0, passes: 48
[errors shown] violations: 0, passes: 48
[320px wide]   violations: 0, passes: 49
All accessibility checks passed.
```

Automated tools only find part of the WCAG issues, so the manual checks below are also needed.

## Manual test log

Fill in this table after running each test yourself.

| Test | Tool | Result | Date / notes |
|---|---|---|---|
| Keyboard only: complete the form, trigger errors, fix them, submit | Keyboard | | |
| Error summary is read out on submit, links jump to fields | NVDA + Chrome | | |
| Same flow | JAWS + Chrome/Edge | | |
| Labels, hints and errors read for each field | NVDA / JAWS | | |
| Table read with row/column headers (Ctrl+Alt+arrows) | NVDA / JAWS | | |
| Success message announced without focus change | NVDA / JAWS | | |
| 200% and 400% browser zoom: no lost content, no horizontal scroll | Chrome | | |
| Windows High Contrast / forced colors | Windows contrast themes | | |
| axe DevTools browser extension scan | axe DevTools | | |
| WAVE scan | WAVE extension | | |
| SSRS report: navigation and table reading in the web portal | NVDA / JAWS | | |
