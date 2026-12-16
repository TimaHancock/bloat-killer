# PR 011: what a program file is, and whether its signature can be trusted

**Status:** 🔨 Being implemented
**Branch:** `pr/011-file-identity-trust`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02)
**Goal:** the **Identity** and **Trust** sections of the context card (PLAN §4.1). Given a program path from any collector, report:
1. **Identity:** description, product, company, version, original file name, size, created and modified dates (from the file's version resource, the details tab in Explorer's Properties).
2. **Trust:** signature status (valid, not signed, invalid...), signed by whom, issued by whom, timestamped by whom, whether it's signed through a Windows catalog rather than in the file, whether it's a Windows component, and the SHA-256.
3. **Bare names** such as `powershell.exe` (deferred from Epic 01) resolved to a full path, the way Windows would find them.

> **Read-only.** The AI runs only mocked tests. Adapter tests use Pester's TestDrive, a temporary folder made for the test.

---

## 1. Pieces

```
Get-BkFileInfo -Path 'powershell.exe'                   (Enrich, new)
   │
   ├─ Resolve-BkExecutablePath  (helper, new)  ──►  C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe
   │     already full → as is; bare name → System32, System, Windows, PATH, then App Paths
   │
   ├─ Get-BkFileItem       (adapter, new)  ──►  size, dates, version resource
   ├─ Get-BkFileSignature  (adapter, new)  ──►  Get-AuthenticodeSignature
   └─ Get-BkFileHash       (adapter, new)  ──►  Get-FileHash -Algorithm SHA256
```

| Piece | Contract |
|---|---|
| `Get-BkFileItem -Path` | `{ FullName; Length; CreationTime; LastWriteTime; FileDescription; ProductName; CompanyName; FileVersion; ProductVersion; OriginalFilename }`; `$null` if there's no file there (missing, or a folder); other errors thrown |
| `Get-BkFileSignature -Path` | `{ Status; StatusMessage; SignatureType; IsOSBinary; SignerSubject; IssuerSubject; TimeStamperSubject }`, all as text or bool; errors thrown |
| `Get-BkFileHash -Path` | the SHA-256 as upper-case hex; errors thrown |
| `Resolve-BkExecutablePath -Path` | a full path, or `$null` when a bare name isn't found or the path is relative with a folder (`bin\x.exe`: relative to what is unknown) |
| `Get-BkFileInfo -Path` | one `BloatKiller.FileInfo` (§2); never throws for a file problem: each part that fails is `$null`, with a verbose message |

### Bare-name search order
Windows starts a bare `name.exe` from: the program's own folder and the current folder (both unknown for a stored entry, so skipped), then `System32`, `System`, the Windows folder, then each folder on `PATH`. The shell (Run keys, shortcuts) also checks **App Paths** (`HKCU`, then `HKLM`, `...\CurrentVersion\App Paths\<name>`). A name without an extension gets `.exe`. The result is a best guess, labelled as such: `RequestedPath` keeps what was stored.

## 2. `BloatKiller.FileInfo`

| Property | Example | Notes |
|---|---|---|
| `RequestedPath` | `powershell.exe` | as given |
| `Path` | `C:\Windows\System32\...\powershell.exe` | resolved; `$null` if it couldn't be |
| `Exists` | `True` | |
| `FileName` | `powershell.exe` | |
| `Description`, `Product`, `Company` | `Windows PowerShell`, ... | version resource |
| `Version`, `ProductVersion` | `10.0.26100.1` | as text, as stored |
| `OriginalFilename` | `PowerShell.EXE.MUI` | what the vendor named it; Phase 3 compares it with `FileName` (masquerading) |
| `SizeKB` | `440.5` | |
| `CreatedAt`, `ModifiedAt` | local time | |
| `SignatureStatus` | `Valid`, `NotSigned`, `HashMismatch`, `NotTrusted`, ... | Windows' own status names |
| `SignatureType` | `Authenticode` or `Catalog` | catalog = signed through a Windows catalog file, not inside the file (normal for Windows components) |
| `IsOSBinary` | `True` | Windows says it ships with Windows |
| `Signer`, `Issuer`, `TimeStamper` | `Microsoft Windows` | the certificate's common name (CN) |
| `SignerSubject` | `CN=Microsoft Windows, O=Microsoft Corporation, ...` | the full subject, for the card |
| `Sha256` | `A1B2...` | |

## 3. Behaviour
| Situation | Handling |
|---|---|
| Bare name not found / relative path with a folder | `Path $null`, `Exists $false`, verbose "Could not find"; no file calls |
| Path given but no file there | `Exists $false`, other fields `$null`; no signature or hash call |
| Version resource empty (scripts, some tools) | those fields `$null` (empty text becomes `$null`) |
| Signature or hash fails (access denied, file locked) | that part `$null`, verbose naming the part and reason; the rest still filled |
| Size and version unreadable (access denied) | `Exists $null` (unknown), verbose; signature and hash still tried |

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Adapters/Get-BkFileItem.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Get-BkFileSignature.ps1` + test | new |
| `src/BloatKiller/Private/Adapters/Get-BkFileHash.ps1` + test | new |
| `src/BloatKiller/Private/Helpers/Resolve-BkExecutablePath.ps1` + test | new |
| `src/BloatKiller/Private/Enrich/Get-BkFileInfo.ps1` + test | new (first file in `Enrich/`) |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.8.0 |

## 5. Out of scope
- Using it anywhere visible: `Get-BloatInfo` (PR 015) shows it. Until then nothing calls it, so the scan is unchanged.
- Replacing the collectors' bare `ExecutablePath`: the collectors report what is stored; the card resolves.
- Checking many files at once (Phase 3 verdicts for every item): a per-path cache then.

## 6. Tests
| Area | Checks |
|---|---|
| `Get-BkFileItem` (TestDrive) | a file → size and dates; missing file, missing folder, a folder → `$null`; empty version fields for a text file |
| `Get-BkFileSignature` (TestDrive) | a made-up unsigned file → `NotSigned`, other fields empty; missing file → throws |
| `Get-BkFileHash` (TestDrive) | the known SHA-256 of `abc`; missing file → throws |
| `Resolve-BkExecutablePath` (file and registry adapters faked) | full path kept; `.exe` added; order System32 → System → Windows → PATH → App Paths (HKCU before HKLM); `%VAR%` and quotes in PATH entries; relative-with-folder and not-found → `$null` |
| `Get-BkFileInfo` (adapters faked) | every field mapped; CN taken from subjects (with and without quotes, CN not first); missing file → no signature or hash call; each part failing → `$null` plus verbose, rest filled |
| Mutation | search order swapped; `.exe` not added; CN parse takes `O=`; missing file still hashed; a failure in one part blanks the others |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** `ConvertTo-BkExpandedPath` (quotes, `%VAR%`), `Read-BkRegistryKey` (App Paths), the adapter and TestDrive patterns. Nothing reads file metadata yet.
- **Complexity check: 12 files, 5 new functions.** Over the line (8 files or 2 new units). Smaller arrangement considered: one adapter `Get-BkFileFacts` doing item, signature and hash together (saves 4 files). **Not taken:** the three can fail independently (a locked file still has a signature; a catalog lookup can fail when reading works), and the card must show what it could get. Separate adapters keep each fake simple. The resolver is a helper because Phase 3's masquerading check needs it on its own.
- **Distribution:** none.

### 1. Architecture
**Two shapes:**

| | A (plan): enricher over three adapters plus a resolver helper | B: collectors resolve and enrich every item during the scan |
|---|---|---|
| Cost | per card: one item, milliseconds to a second (hash) | every item on every scan: about 1,100 items × signature check, likely minutes |
| Scan output | unchanged | grows; Phase 3 consumes it anyway |

**Pick: A.** The card needs one file at a time; the scan stays fast. Phase 3 will call the same enricher per item with a cache, deciding then.

**Red flags:**
| # | Flag | Finding | Fix |
|---|---|---|---|
| 2 | Information leakage | The CN parsing rule could be repeated by the HTML card | Only `Get-BkFileInfo` parses subjects; the card shows its `Signer` |
| 6 | Two ways to do one task | `Resolve-BkExecutablePath` vs collectors' own path logic | Collectors normalise stored text (`ConvertTo-BkExpandedPath`); only the resolver searches folders. Its help says so |
| others | — | None | — |

**Security:** read-only. `Get-AuthenticodeSignature` and `Get-FileHash` read the file; nothing is run, nothing sent anywhere (PLAN §0 fully offline).

**Realistic failure:** a file held open exclusively by its program, so it can't be hashed. Handled: `Sha256 $null` with a verbose message; signature and version still shown. Tested with a throwing fake.

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | Under the PS 5.1 `Signature` object, `SignatureType` and `IsOSBinary` may be missing on older builds | The adapter reads them only if present, else `$null` |
| Low | `Get-Item` on a path with `[` or `]` treats them as wildcards | Use `[IO.FileInfo]`, no wildcards |
| Low | Version resource fields are often empty strings, not missing | Empty text becomes `$null` |
| Low | A subject's CN can be quoted when it contains a comma (`CN="Fake, Inc."`) | Parser handles both, tested |

### 3. Tests
Every §6 row names a test. Added from this review: a path with `[` in TestDrive; quoted CN.

### 4. Performance
Per card: one file stat, one version read, one signature check (catalog-signed files take longer: tens of ms, **unknown** here), and one full read for the hash (a 100 MB file is about a second). Fine for one card. Not used by the scan.

### Build order
1. Three adapters with TestDrive tests
2. Resolver with faked adapters
3. Enricher with faked adapters
4. 0.8.0, CHANGELOG, gates, mutation, PR review
