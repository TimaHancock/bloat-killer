# PR 017: `Export-BloatInfoCard -Redact`, the card as text you can share

**Status:** 🔨 Being implemented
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
