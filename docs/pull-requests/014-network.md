# PR 014: which ports a process listens on and who it talks to

**Status:** ✅ Implemented and self-reviewed (§11 plan, §12 PR); merged into `epic/02-enrichment`. You test it with Epic 02
**Branch:** `pr/014-network`, merging into `epic/02-enrichment`
**Phase:** 2 (Epic 02)
**Goal:** the network part of the card's Behaviour section (PLAN §4.1). For one process:
1. **Listening ports:** the TCP ports it listens on and the UDP ports it holds open, and whether other computers could reach them or only this one could.
2. **Connections:** the TCP connections it has open, to which address and port, and in what state.

The rest of Behaviour (CPU now and average, memory, handles, threads, uptime) already comes from the process collector (PR 002).

> **Read-only.** The AI runs only mocked tests on made-up processes. Nothing is queried on your machine.

---

## 1. Pieces

| Piece | Kind | Contract |
|---|---|---|
| `Get-BkNetEndpoint -ProcessId` | Adapter, new | The process's TCP connections ([`Get-NetTCPConnection`](https://learn.microsoft.com/powershell/module/nettcpip/get-nettcpconnection)) and UDP endpoints ([`Get-NetUDPEndpoint`](https://learn.microsoft.com/powershell/module/nettcpip/get-netudpendpoint)), both asked for this process only (`-OwningProcess`), as `BloatKiller.NetEndpoint { Protocol; LocalAddress; LocalPort; RemoteAddress; RemotePort; State }`. UDP has no remote side or state (`$null`). None found (the cmdlet's own "not found" error ID) → nothing; process ID 0 → nothing, no query; other errors, including a missing NetTCPIP module, are thrown |
| `Get-BkNetworkActivity -ProcessId` | Enrich, new | `BloatKiller.NetworkActivity { Listening; Connections }`, built from the adapter |

`Listening` holds `BloatKiller.ListeningPort { Protocol; Address; Port; NetworkReachable }`.
`Connections` holds `BloatKiller.Connection { LocalPort; RemoteAddress; RemotePort; State; IsLoopback }`.

## 2. Rules

| Situation | Handling |
|---|---|
| TCP in state `Listen` | a listening port |
| Any UDP endpoint | a listening port: UDP has no connections, an open port is all there is. So a client's UDP port (a DNS lookup's, a browser's) is listed too |
| TCP in any other state except `Bound` (`Established`, `TimeWait`, `CloseWait`...) | a connection. `Bound` has no remote side, so it is neither |
| Listening address `127.x.x.x`, `::1` (or IPv4 `127.x` written as IPv6) | `NetworkReachable $false`: only programs on this computer can connect |
| Any other listening address, including `0.0.0.0` and `::` (all network cards) | `NetworkReachable $true`. The firewall may still block it; this says the program asked to be reachable |
| Remote address is loopback, or the connection's own local address (§12) | `IsLoopback $true`: the process talks to another program on this computer, not the network. Another address of this computer is not recognised |
| Address that doesn't parse | treated as not loopback |
| Process ID 0 (System Idle) | empty result, no query (in the adapter, §12): Windows lists closed connections waiting to time out under ID 0, they aren't the Idle process's |
| Process has no endpoints, or has exited | empty lists (Windows reports "not found", which is not an error here) |
| Order | listening: protocol, port, address. Connections: remote address, remote port, local port. Addresses sort by number, IPv4 first (§12) |

Addresses are shown as numbers. Names are not looked up (see §5).

## 4. Files
| File | Change |
|---|---|
| `src/BloatKiller/Private/Adapters/Get-BkNetEndpoint.ps1` + test | new |
| `src/BloatKiller/Private/Enrich/Get-BkNetworkActivity.ps1` + test | new |
| `CHANGELOG.md`, `BloatKiller.psd1` | 0.11.0 |

## 5. Out of scope
- **Looking up names for remote addresses** (reverse DNS): it sends network traffic and tells a DNS server which addresses this computer talks to.
- **Reputation or location of addresses:** needs an outside service (the VirusTotal decision applies).
- **Bytes sent and received per process:** Windows only keeps this through event tracing (ETW), which needs a running trace.
- **A network column in the scan:** one query per process would slow it. The card asks for one process.
- **Ports opened by Windows on a program's behalf.** Web servers that use Windows' built-in HTTP service (http.sys) listen under the System process (ID 4), not the program. This is noted as a known limit in the card.

## 6. Tests
| Area | Checks |
|---|---|
| `Get-BkNetEndpoint` (`Get-NetTCPConnection` and `Get-NetUDPEndpoint` faked; every test checks the fakes were called, so no real query runs) | both asked for this process only; TCP fields and state as text; UDP has `$null` remote and state; "not found" from either → nothing from that one, the other still returned; ID 0 → nothing, neither asked; access denied and a missing command (also ObjectNotFound) thrown |
| `Get-BkNetworkActivity` (adapter faked) | listen vs connection vs bound split; UDP is listening; reachable for `0.0.0.0`, `::`, a LAN address; not reachable for `127.0.0.1`, `127.5.5.5`, `::1`, `::ffff:127.0.0.1`, `::ffff:127.5.5.5`; remote loopback and own-address flagged; bad address not loopback; no endpoints → empty lists; ordering with every tie-break |
| Mutation | listen filter removed; bound not excluded; IPv4-in-IPv6 not unwrapped; "not found" rethrown; ID 0 guard removed; sort removed |

---

## 11. Plan review (self-review with `gstack-plan`, per docs/WORKFLOW.md)

### Scope challenge
- **Already exists:** nothing in the module reads network state. Windows has `Get-NetTCPConnection` and `Get-NetUDPEndpoint` (module NetTCPIP, in Windows PowerShell 5.1 and PowerShell 7 on Windows 8 and later). Both filter by `-OwningProcess` inside Windows, so only this process's rows come back. `netstat -ano` was considered: it needs text parsing and lists every process.
- **Minimum:** one adapter, one enricher. 6 files: under the line.
- **Distribution:** none. NetTCPIP ships with Windows.

### 1. Architecture
**Two shapes:**

| | A (plan): adapter returns plain endpoints, enricher sorts them into listening and connections | B: one function that queries and sorts |
|---|---|---|
| System access | only the adapter, per PLAN §3 | mixed into the rules |
| Testing | the rules (reachable, loopback, bound) tested with plain objects | every rule test fakes two Windows cmdlets |

**Pick: A.** The adapter hides the two cmdlets, their different shapes and the "not found" error behind one list of endpoints. The enricher holds the rules.

**Red flags:** none. "Not found" handling lives in the adapter only. The loopback rule is used twice in the enricher, once for listening and once for connections: one local function, not two copies.

**Security:** read-only, nothing leaves the computer (no DNS, no outside service). Remote addresses are personal-ish data; PR 016's redaction must cover them if exported. Noted for PR 016.

**Realistic failure:** `Get-NetTCPConnection -OwningProcess N` writes an `ObjectNotFound` error when the process has no connections. A plain `-ErrorAction Stop` would turn every quiet process into an error. Handled: the adapter treats only that error as "none" (by its error ID since §12; the category alone also matches a missing command).

### 2. Code quality
| Severity | Finding | Change to plan |
|---|---|---|
| Medium | `0.0.0.0` / `::` look like "nothing" but mean "every network card" | Rule in §2, with tests |
| Medium | ID 0 rows are closed connections, not the Idle process's | ID 0 → empty, no query |
| Low | IPv4 loopback can appear written as IPv6 (`::ffff:127.0.0.1`) | unwrapped before the check |
| Low | `State` is a Windows enum; the card wants text | converted to text in the adapter |

### 3. Tests
Every §6 row names a test. The adapter tests check that each fake ran, so a broken fake cannot fall through to a real query.

### 4. Performance
Two queries, each filtered by Windows to one process: tens to a few hundred milliseconds, once per card. Sorting a handful of rows: instant.

---

## 12. PR review (self-review, per docs/WORKFLOW.md)

Reviews run: built-in code review (high), then standards and spec review by two read-only sub-agents. Nothing was run against your machine.

| Finding (review) | Fix |
|---|---|
| A missing NetTCPIP module raises an error with the same category (ObjectNotFound) as "no rows", so the card would say "no network activity" instead of failing (code, **important**) | Only the cmdlet's own error ID (`CmdletizationQuery_NotFound_OwningProcess`) means "none"; tested with a missing-command error |
| ID 0 guard sat in the enricher; the adapter promised "one process" but would return every closed connection for ID 0 (code) | Guard moved into the adapter |
| A connection to the computer's own LAN address showed as network traffic (code) | The connection's own local address counts as loopback; other addresses of this computer are not recognised (help says so) |
| UDP client ports (a browser's, DNS lookups) show as listening and reachable (code) | Kept, as in §2 (UDP has no "listening" state to tell them apart); help and §2 say so. The card (PR 016) labels UDP separately |
| Addresses sorted as text: `10.x` before `9.x`, and the order of `::` vs `0.0.0.0` depended on the culture (code; found again when the tie-break test was added) | Numeric sort key: IPv4, then IPv6, by address bytes; unparseable text last |
| On PowerShell 7, .NET already treats `::ffff:127.0.0.1` as loopback, so removing the unwrap went unnoticed there (spec) | Test for `::ffff:127.5.5.5`, which .NET 7 misses without the unwrap |
| Sort tie-breaks untested (spec) | Same port on two addresses; same remote on two local ports |
| Two adapter tests didn't check both fakes ran (code) | They do now |
| TCP/UDP chosen twice, once per row (standards) | One map, chosen once per protocol |
| PLAN.md §3 named the enricher `Get-BkNetwork` (standards) | Renamed there |
| PLAN §4.1 asks for a connection count (spec) | The card counts `Connections` (PR 016) |
| The adapter test imports NetTCPIP for the real `State` enum type (standards, spec) | Kept: loading the type runs no query; comment added |

Not taken: comparing remote and local addresses as parsed values rather than text (Windows writes both the same way); data-clump types for address and port (the repo uses flat typed objects).

### Mutation testing (each broke at least one test)
"not found" rethrown; every error swallowed; category-only check (the original code); `-OwningProcess` dropped; state not converted to text; listen filter removed; Bound kept; ID 0 guard removed; own-address rule removed; IPv4-in-IPv6 not unwrapped (on 5.1, and on 7 after the new test); text sort; IPv4/IPv6 order swapped; each tie-break removed; reachability inverted.

### Not testable here (your Epic 02 test checks it)
Real ports and connections, and Windows' real "not found" error ID (taken from how PowerShell builds these cmdlets; if it differs, a quiet process shows an error instead of empty lists, so it can't hide anything).