# PR 017: `Export-BloatInfoCard -Redact`, the card as text you can share

**Status:** ✅ Implemented, reviewed
**Branch:** `pr/017-export-redact`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02)
**Goal:** the card as plain text you can save, or paste to someone (including an AI), with the details that identify you and this computer taken out. This is the epic's done test (PLAN §7): "redaction removes the username, computer name and domain (not just profile paths)".

```powershell
Get-BloatInfo FakeUpdater -Scan $scan | Export-BloatInfoCard -Redact | Set-Clipboard
Get-BloatInfo FakeUpdater -Scan $scan | Export-BloatInfoCard -Redact -Path .\card.txt
```

> **Read-only towards the system.** The only thing written is the file you name with `-Path`. The AI runs only mocked tests on made-up cards.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Get-BkCardSection -Card` | Report, new | The card's sections as an ordered list of `{ Label; Text }`: the same lines the console shows. The console view, this export and the HTML page (PR 018) all use it, so they can't drift apart. Moved out of `BloatKiller.Format.ps1xml`, whose card view now only asks it for each label |
| `ConvertTo-BkRedactedText -Text -Card` | Report, new | Text with the identifying details replaced (§2) |
| `Export-BloatInfoCard -Card [-Redact] [-Path]` | **Public**, new | Each piped card as text (`Label: value` lines, cards separated by a rule). Without `-Path`: the text. With `-Path`: written there as UTF-8 (`-WhatIf` and `-Confirm` work), nothing returned. A note at the top says whether it is redacted |
| `Set-BkFileText -Path -Text` | Adapter, new | Writes a text file (UTF-8): the one place the module writes a file |

## 2. Redaction rules

| What | Becomes | How it is found |
|---|---|---|
| Your user name | `<user>` | `USERNAME` |
| This computer's name | `<computer>` | `COMPUTERNAME` |
| Your domain | `<domain>` | `USERDOMAIN`, `USERDNSDOMAIN` |
| Other accounts on the card (process owners, a service's account, a task's run-as user) and their domains | `<user>`, `<domain>` | read from the card. Built-in accounts stay: `SYSTEM`, `LOCAL SERVICE`, `NETWORK SERVICE`, `LocalSystem`, and the `NT AUTHORITY`, `NT SERVICE`, `BUILTIN` prefixes. They identify no one and help the reader |
| Any profile folder: `C:\Users\<name>\` | `C:\Users\<user>\` | by pattern, so other users' folders are covered too. `Public` and `Default` stay |
| Account IDs (SIDs `S-1-5-21-…`) | `<SID>` | by pattern |
| Private network addresses: `10.x`, `172.16–31.x`, `192.168.x`, `169.254.x`, `fe80:…`, `fc00::/7` | `<private-ip>` | by pattern |

- Names are matched whole and ignoring case: user `ann` doesn't touch `annual.exe`.
- Longer names go first, so `CORP.EXAMPLE.COM` is replaced before `CORP`.
- **Kept:** public remote addresses (they are what a reader needs to judge a connection), file hashes, publisher names, paths outside profiles.

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Report/Get-BkCardSection.ps1` + test | new; logic moved from the format file |
| `src/BloatKiller/Private/Report/ConvertTo-BkRedactedText.ps1` + test | new |
| `src/BloatKiller/Public/Export-BloatInfoCard.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Set-BkFileText.ps1` + test | new |
| `src/BloatKiller/BloatKiller.Format.ps1xml` | card view calls `Get-BkCardSection` |
| `tests/Unit/Public/Get-BloatInfo.Tests.ps1` | view tests move to `Get-BkCardSection`; one check stays that the console shows them |
| `BloatKiller.psd1`, `CHANGELOG.md`, `README.md` | export, 0.14.0, usage |

## 5. Out of scope
- HTML: PR 018.
- Redacting names that only appear inside command-line arguments in other forms (a user name spelled differently, an email address). The export's note says to read it before sharing.
- Public remote addresses (kept, see §2).

## 6. Tests
| Area | Checks |
|---|---|
| `Get-BkCardSection` | every label in order; the values the console view showed in PR 016 (moved tests); `?` for unknowns; host and not-running wording; a card read back from `Export-Clixml` (missing fields) still renders |
| `ConvertTo-BkRedactedText` (environment names passed in by the test, not read) | user, computer, domain and DNS domain; other owners from the card; built-in accounts kept; profile folders of any user, `Public` kept; SIDs; each private range, public addresses kept; whole-word and case-insensitive; longer names first |
| `Export-BloatInfoCard` (`Set-BkFileText` faked) | text for one and several cards; `-Redact` applies to every line and the note says so; `-Path` writes once with all cards and returns nothing; `-WhatIf` writes nothing |
| `Set-BkFileText` (TestDrive) | writes UTF-8 text; overwrites |
| Console view | `Get-BloatInfo`'s card still shows each section (one test) |
| Mutation | each redaction rule removed; built-in accounts redacted anyway; word boundary removed; order not by length; `-Redact` ignored; `-WhatIf` ignored |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** the card (PR 016) and its console view. The view's text lives in XML scriptblocks, outside lint and strict mode, and an export or HTML page would have to copy it. Moving it to one function is the smallest way to have one rendering.
- **Size:** 13 files, 4 new functions: past the 8-file line. The HTML page was already split off (PR 018). 4 files are tests.
- **Distribution:** the manifest exports `Export-BloatInfoCard`.

### 1. Architecture
**Two shapes:**

| | A (plan): redact the rendered text | B: redact the card object, then render |
|---|---|---|
| Coverage | everything that reaches the reader passes through it, including command lines and paths inside any field | each field must be known to be redactable; a new field leaks until someone remembers |
| Risk | a name that is also a common word gets replaced (`<user>`) | none of that, but leaks are silent |

**Pick: A.** A missed field fails safe in A and leaks silently in B. Whole-word matching keeps the over-replacement small.

**Red flags:**
- *Two ways to do one task:* console view, export and HTML each rendering → one `Get-BkCardSection`.
- *Hand-synced list:* the section labels are defined once there; the view lists them by name (a test checks the view and the function give the same labels).

**Security:** this is the feature that lets card text leave the computer. It is opt-in (`-Redact`), and the note at the top says what was and wasn't removed. Without `-Redact` the export is the same as the console.

**Realistic failure:** a user name that is also part of a program name (`Max` and `MaxVPN.exe`). Whole-word matching leaves `MaxVPN.exe`; a path `C:\Users\Max\` is still caught by the profile rule.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | the environment's names must be testable without reading this computer's | `ConvertTo-BkRedactedText` takes them as a parameter, defaulting to the environment |
| Medium | a card read back from `Export-Clixml` may lack fields; strict mode would stop the rendering | `Get-BkCardSection` reads missing fields as empty (strict mode off inside it, with the reason) |
| Low | `-Path` writes a file | `SupportsShouldProcess`, through one adapter |

### 3. Tests
Every §6 row names a test. Redaction tests pass their own made-up names.

### 4. Performance
Rendering: a few hundred lines per card. Redaction: one pass per name and pattern over that text.

## 12. Review fixes

Reviews run: built-in code review (high), then standards and spec review by two read-only sub-agents. Nothing was run against your machine.

| Finding (review) | Fix |
|---|---|
| A Process card's "How it starts" printed the domain account of a related service in clear, even with `-Redact`: accounts were read only from owners and the item itself (code; **important**) | Accounts come from every service and task the card lists too |
| `-Redact` threw on a card that lacks fields (read back from a file), though the renderer was built for such cards (code; **important**) | Strict mode off inside the redaction too, with the reason; test on a partial card |
| Entra ID (Azure AD) users' SIDs `S-1-12-1-…` survived redaction (code; **important**) | Matched with `S-1-5-21-…` |
| A name that matched nothing (`Get-BloatInfo 'Typo*' \| Export-BloatInfoCard -Path x`) overwrote the file with only the header (code; **important**) | No cards: a warning, nothing written, nothing returned |
| `Export-BloatInfoCard -Card $list` merged every card into one garbled block (code; **important**) | `-Card` takes a list; one block per card |
| One failing section (an older card's task run with no task name) blanked the whole console card (code; **important**) | Each section renders on its own: a failure reads `? (could not show this part: …)`; task runs without a name are skipped |
| A user named `User` turned `<user>` into `<<user>>` (code) | Names are never replaced right after `<` |
| A file version like `10.2.0.15.3` lost a part to `<private-ip>` (code) | Longer dotted numbers aren't addresses. A 4-part version in a private range (`10.2.0.15`) is still replaced: the safe side, noted in the help |
| `C:\Users\bob --verbose` lost `--verbose`; `C:/Users/bob/` wasn't caught (code) | An unquoted name ends at ` -`, `;`, `\`, `/`, a quote or the line end; `/` accepted |
| The same lookup was pasted into all 17 view lines, and docs named a `Show-BloatInfo` not yet built (code: proactive-helpers rule) | One helper, `Get-BkCardSectionText`; each line calls it; the reference removed until PR 018 |
| The DNS domain stayed in clear inside host names: `\\PC01.corp.example.com`, `https://intranet.corp.example.com` (the guard refused a name after a dot) (spec; **important**: the epic's done test) | A dot before a name is allowed; test with both host-name forms |
| A task running as a group (`Users`) made `Users` a `<user>` name, turning `C:\Users\Public` into `C:\<user>\Public` (spec) | Well-known groups (Users, Administrators, INTERACTIVE, Authenticated Users...) are built-ins |
| `IIS APPPOOL\<pool>` kept the pool name, often a site's (spec) | The pool name is redacted; `IIS APPPOOL` itself stays |
| The console view rendered each card 17 times, about 200 ms a card (spec, standards) | The view's lines share one render: `Kind`, its first line, renders afresh and the rest reuse it for the same card object. 22 ms a card; an edited card shows its change the next time |
| A test character `é` in a file without BOM: PowerShell 5.1 read it garbled, so the test no longer tested it (standards) | Built in code: `[char]0xE9` |
| Strict mode off in two functions isn't allowed by 001 §3.5 (standards) | §3.5 now names the exception and its reason |
| A test read this computer's name, against the plan (standards, spec) | It sets a made-up `COMPUTERNAME` for this process during the test |
| The built-in list repeated the virtual-domain list (standards) | Built from it |
| The export test checked the redaction mock's own output (standards) | It checks each card's own text and card are passed to the redactor, and that its result is what is exported |
| PLAN.md §5 still described `-Name foo.exe` and `%USERPROFILE%` (spec) | Updated |
| (found while testing) IPv6 remote addresses printed as `fd12::7:443`, port unreadable | Shown in brackets: `[fd12::7]:443` |
| (found while testing) A local account `FAKEPC01\ann` made the computer name `<domain>` | This session's names are registered first, so it reads `<computer>\<user>` |
| (found while testing) PowerShell 5.1 can't parse a bare `if` as a hashtable value | Sections are now scriptblocks |

**Mutation checks** (each change made on purpose, one at a time; every one failed tests): SID rule, Entra SIDs, profile rule, `Public` kept, `/` and ` -` and `;` stops, 172.16–31 range, IPv6 private range (after adding a multicast `ff02::fb` keep test), zone ID, dotted-number guards both sides, built-ins redacted anyway, virtual domains, UPN split, whole-word guards, placeholder guard, longest first, this session's names first, a service's account, a task's run-as, a group run-as kept, the dot before a domain, IIS pool names, the view cache (fresh on Kind, per card, at all), related services' and tasks' accounts, strict mode on, `-Redact` ignored, the note, `-WhatIf` ignored, empty sections, indentation, the separator, `-Path` ignored, `-Card` list, empty input, IPv6 brackets, IPv4 not bracketed, list caps, per-section failure, nameless task run.

**Not changed (judgement calls, recorded):** the `ConvertTo-BkRedactedText` closure that fills its name table (local to the function); the placeholder list written in the export note, both helps and the CHANGELOG (no new rule is planned; the redaction tests name each placeholder); the `DOMAIN\user` split here and in the task collector (they answer different questions: is it me, versus what to hide); console value tests staying in `Get-BloatInfo.Tests.ps1` rather than moving (same coverage, through the real view); empty sections left out of the export (the console shows them as blank lines); `-Environment` read from `$env:` outside an adapter (as elsewhere in the module).

- Dropped as redundant: a `>` lookahead next to the `<` lookbehind (a placeholder always has both; one guard is enough, and the mutation proved the second untestable).
- **Harness bug found and fixed:** the mutation runner read the failure count with `(Get-Content $out)[-1]`. For one line of output that is the string's last *character*, so 10, 20 or 30 failures read as "0". It could only make a caught mutation look like a survivor, never the other way; it now uses `@(…)[-1]`. Some "survivors" in PRs 013–016 that got extra tests may have been caught already; the extra tests did no harm.

**Gates:** 928 tests pass on PowerShell 7 and 5.1; lint clean.