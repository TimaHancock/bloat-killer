# PR 018: `Show-BloatInfo`, the card as a local HTML page

**Status:** 🔨 Being implemented
**Branch:** `pr/018-show-html`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02), the last PR of the epic
**Goal:** the context card in your browser, easier to read than the console for a long card or several cards (PLAN.md §3: "`Show-BloatInfo` opens the same card as a local HTML page").

```powershell
Get-BloatInfo FakeUpdater -Scan $scan | Show-BloatInfo           # writes a page to your temp folder and opens it
Get-BloatInfo 'Fake*' -Scan $scan | Show-BloatInfo -Redact -Path .\cards.html
```

> **Read-only towards the system.** The only things it does are write the page you see and ask Windows to open it with your default browser. The AI runs only mocked tests on made-up cards.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Get-BkReportSection -Card [-Redact]` | Report, new | The card's sections (`Get-BkCardSection`), each section's text redacted when asked. The one way the export and the page get their text |
| `Get-BkReportNote [-Redact]` | Report, new | The note at the top of an export or page: redacted or not, and what was replaced. Moved out of `Export-BloatInfoCard` |
| `ConvertTo-BkCardHtml -Card -Redact` | Report, new | A whole HTML page: the note, then one table per card (label, text). Every value HTML-encoded; no script, no outside resource; a Content-Security-Policy that forbids scripts |
| `Open-BkDocument -Path` | Adapter, new | Opens a file with its default program (`Invoke-Item`) |
| `Show-BloatInfo -Card [-Redact] [-Path]` | **Public**, new | Cards from the pipeline into one page, written to `-Path` (default: `BloatKiller-cards-<time>.html` in your temp folder), then opened. Returns the file path. `-WhatIf` writes and opens nothing. No cards: a warning, nothing written |
| `Export-BloatInfoCard` | changed | Uses `Get-BkReportSection` and `Get-BkReportNote`; redaction is now per section, so labels are never touched |

## 2. Decisions
- **Cards come from the pipeline only** (`Get-BloatInfo x | Show-BloatInfo`), like `Export-BloatInfoCard`. Name lookup, scan reuse and its errors stay in one command (`Get-BloatInfo`).
- **Redact the text, then encode it.** Redaction on the HTML would see `&amp;` and tags, and its placeholders (`<user>`) would become tags. Encoding last shows them as text.
- **The page is static.** Values come from the computer (command lines, task names, file descriptions) and could hold `<script>`. Everything is encoded, and the page's policy forbids scripts anyway.
- **Temp folder by default**, so `Show-BloatInfo` alone leaves nothing in your working folder; one new file per call (time in the name), never overwriting another page.

## 3. Files
| File | Change |
|---|---|
| `Private/Report/Get-BkReportSection.ps1`, `Get-BkReportNote.ps1`, `ConvertTo-BkCardHtml.ps1` + tests | new |
| `Private/Adapters/Open-BkDocument.ps1` + test | new |
| `Public/Show-BloatInfo.ps1` + test | new |
| `Public/Export-BloatInfoCard.ps1` | uses the two helpers |
| `BloatKiller.psd1`, `CHANGELOG.md`, `README.md` | export, 0.15.0, usage |

## 4. Out of scope
- An overall report of the whole scan (Epic 03, with verdicts).
- Styling beyond a readable table; dark mode follows the browser (`prefers-color-scheme`).

## 5. Tests
| Area | Checks |
|---|---|
| `Get-BkReportSection` | sections in order; with `-Redact` each section's text redacted (made-up names), labels untouched; without, unchanged |
| `Get-BkReportNote` | the two notes; the redacted one names every placeholder |
| `ConvertTo-BkCardHtml` | the note, every label and value; `<script>` in a value comes out encoded; a placeholder `<user>` reads as text; line breaks kept; several cards; the policy forbids scripts; no `http` resource |
| `Show-BloatInfo` (file writer and opener faked) | default path in temp with the time; `-Path`; writes once, opens once, returns the path; `-WhatIf` neither; `-Redact` passed through; no cards: warning, nothing |
| `Open-BkDocument` (`Invoke-Item` faked) | passes the literal path |
| `Export-BloatInfoCard` | existing tests still pass; a label is never redacted |
| Mutation | encoding removed; policy removed; redaction ignored; `-WhatIf` ignored; open skipped; empty guard |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the renderer (`Get-BkCardSection`), the redactor, the file writer (`Set-BkFileText`), the note (inside the export). The page needs only HTML around them and a way to open it.
- **Minimum:** the redact-per-section step and the note would otherwise be copied from the export into the page, so they become two small helpers in this PR (proactive-helpers rule).
- **Size:** 13 files, 5 new functions, past the 8-file line. 5 files are tests and 3 are the manifest and docs; the code is small functions. Splitting the page from its helpers would leave the helpers with one caller. Accepted.
- **Distribution:** the manifest exports `Show-BloatInfo`.

### 1. Architecture
**Two shapes:**

| | A (plan): page from the sections, in PowerShell | B: page from the exported text (wrap the text in `<pre>`) |
|---|---|---|
| Reading | a table: label beside value, long text wraps | one block of monospace text |
| Code | one function builds the table | almost none |
| Sharing | same sections and redaction as the export | the same |

**Pick: A.** The reason for a page is that it reads better than the console; `<pre>` text doesn't. The table function is about 40 lines.

**Red flags:**
- *Two ways to do one task:* redaction per card in the export and per section in the page → one `Get-BkReportSection`, both use it.
- *Hand-synced list:* the note → one `Get-BkReportNote`.

**Security:** the page shows text taken from the computer, so it is the injection point of this epic: encode everything (`WebUtility.HtmlEncode`), and a `Content-Security-Policy` of `default-src 'none'; style-src 'unsafe-inline'` so even a missed value can't run a script or load anything. The page is opened with the default browser via `Invoke-Item`, a local file.

**Realistic failure:** no default program for `.html` (a locked-down machine). `Invoke-Item` fails; the page was already written, so the error says where it is.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | `Invoke-Item` failing would lose the path | `Show-BloatInfo` writes first, and on an open failure writes an error that names the file, and still returns the path |
| Low | one file per call fills the temp folder | small text files in the user's temp; Windows' cleanup handles it. Noted in help |

### 3. Tests
Every §5 row names a test; mutation list in §5.

### 4. Performance
One render per card (already measured: about 6 ms) plus encoding: negligible next to the scan.

## 12. Review fixes

Reviews run: built-in code review (high; fixes in the commit before this one), then standards and spec review by two read-only `reviewer` agents (Sonnet). Nothing was run against your machine. Gates after the fixes: 974 tests green on PowerShell 7 and 5.1, lint clean.

| Finding (review) | Fix |
|---|---|
| Standards: no violation of a documented standard | none needed |
| The page showed sections with no text (an empty Notes), while the text export skips them (spec) | The page leaves out a section with no text, like the export; test, shown to fail without the filter |
| The plan review promised "noted in help" that each call leaves a new temp file; the help didn't say (spec) | `Show-BloatInfo` help says each call writes a new file and nothing deletes them |
| An inline comment on the bare `$full` line read like a stray variable (standards, minor) | Comment moved above the line |
| Left as is: the `.html`/`.htm` path check, the card's `<h2>` heading, the write-failure error, the page's name lookup by the `Name` label, the two similar collect-and-warn blocks in Show-BloatInfo and Export-BloatInfoCard, `Open-BkDocument` as a wrapper (spec, standards judgement calls) | Each is small and tested; the wrapper is the adapter seam tests fake; two callers don't justify a shared helper yet |
