# PR 014: which ports a process listens on and who it talks to

**Status:** 🔨 Being implemented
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
| `Get-BkNetEndpoint -ProcessId` | Adapter, new | The process's TCP connections ([`Get-NetTCPConnection`](https://learn.microsoft.com/powershell/module/nettcpip/get-nettcpconnection)) and UDP endpoints ([`Get-NetUDPEndpoint`](https://learn.microsoft.com/powershell/module/nettcpip/get-netudpendpoint)), both asked for this process only (`-OwningProcess`), as `BloatKiller.NetEndpoint { Protocol; LocalAddress; LocalPort; RemoteAddress; RemotePort; State }`. UDP has no remote side or state (`$null`). None found → nothing; other errors are thrown |
| `Get-BkNetworkActivity -ProcessId` | Enrich, new | `BloatKiller.NetworkActivity { Listening; Connections }`, built from the adapter |

`Listening` holds `BloatKiller.ListeningPort { Protocol; Address; Port; NetworkReachable }`.
`Connections` holds `BloatKiller.Connection { LocalPort; RemoteAddress; RemotePort; State; IsLoopback }`.

## 2. Rules

| Situation | Handling |
|---|---|
| TCP in state `Listen` | a listening port |
| Any UDP endpoint | a listening port: UDP has no connections, an open port is all there is |
| TCP in any other state except `Bound` (`Established`, `TimeWait`, `CloseWait`...) | a connection. `Bound` has no remote side, so it is neither |
| Listening address `127.x.x.x`, `::1` (or IPv4 `127.x` written as IPv6) | `NetworkReachable $false`: only programs on this computer can connect |
| Any other listening address, including `0.0.0.0` and `::` (all network cards) | `NetworkReachable $true`. The firewall may still block it; this says the program asked to be reachable |
| Remote address is loopback | `IsLoopback $true`: the process talks to another program on this computer, not the network |
| Address that doesn't parse | treated as not loopback |
| Process ID 0 (System Idle) | empty result, no query: Windows lists closed connections waiting to time out under ID 0, they aren't the Idle process's |
| Process has no endpoints, or has exited | empty lists (Windows reports "not found", which is not an error here) |
| Order | listening: protocol, port, address. Connections: remote address, remote port, local port |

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
| `Get-BkNetEndpoint` (`Get-NetTCPConnection` and `Get-NetUDPEndpoint` faked; every test checks the fakes were called, so no real query runs) | both asked for this process only; TCP fields and state as text; UDP has `$null` remote and state; "not found" from either → nothing from that one, the other still returned; other errors thrown |
| `Get-BkNetworkActivity` (adapter faked) | listen vs connection vs bound split; UDP is listening; reachable for `0.0.0.0`, `::`, a LAN address; not reachable for `127.0.0.1`, `127.5.5.5`, `::1`, `::ffff:127.0.0.1`; remote loopback flagged; bad address not loopback; ID 0 → empty with no query; no endpoints → empty lists; ordering |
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

**Realistic failure:** `Get-NetTCPConnection -OwningProcess N` writes an `ObjectNotFound` error when the process has no connections. A plain `-ErrorAction Stop` would turn every quiet process into an error. Handled: the adapter catches that category only.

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
