# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Platform map

This repo is described by the fleet's machine-checked platform map in hub:
[`../../../docs/platform-map/`](../../../docs/platform-map/) — 157 nodes · 151 edges · 6 views, half of it
**re-derived from these repos on every check** (compose services, cron and SQS-poller manifests,
systemd units, cloudflared hostnames, `.gitmodules`, self-hosted runner labels and every workflow
file).

**If you add, remove or rename anything it describes — a container, cron, poller, systemd unit,
tunnel hostname, Taskfile deploy verb, workflow, submodule, runner label, box, AWS lever, surface or
bridge — edit the map in the same commit**, then run `task platform-map:check` from hub root. The
derived half is read straight out of the repo, so an un-mirrored change is a **red gate**, not a
stale doc — and hub CI checks this repo at its **default-branch tip**, not at hub's gitlink, so the
gate can go red in hub because of a merge here.

Which YAML, which id convention, which file each fact is derived from:
[`../../../.claude/rules/platform-map.md`](../../../.claude/rules/platform-map.md) (path-scoped — it loads by
itself when you touch a compose file, a manifest, a workflow, a tunnel config, a systemd directory, a
Taskfile or `.gitmodules`). The narrative is
[`../../../.claude/skills/platform-architecture/references/platform-map.md`](../../../.claude/skills/platform-architecture/references/platform-map.md).

## Multi-phase work

Large multi-phase work uses the **`phased-execution`** skill (`/phased-execution`) — one phase per session.
Plans live in the hub repo's `docs/plans/<slug>.md`, per-phase handoffs in `docs/handoffs/<slug>/`, durable
facts in the memory index. See the hub `CLAUDE.md` + `.claude/rules/phased-execution.md`.

## What This Repo Is

The TheMarketRobo SDK for MQL4/MQL5 — a connectivity and lifecycle management library (not trading logic) that connects MetaTrader Expert Advisors and Custom Indicators to the TheMarketRobo platform. This is a git submodule (`TheMarketRobo/sdk-mql5-lib`) consumed by the parent sample repo at `Include/themarketrobo/`.

The parent repo (`mql5-sample-lib`) contains the sample integrations. The standard library the headers include (`<Object.mqh>`, `<Arrays/…>`) ships with MetaTrader and is in neither repo. SDK development happens here; integration examples live in the parent.

## Language

MQL4/MQL5 (C++-like). Files are `.mqh` headers — no standalone compilation. Compilation requires MetaEditor (MetaTrader IDE); there is no CLI build system. Only MetaEditor proves that a change compiles (a pull request that changes a header waits for that proof: "The compile check" below), and only a chart shows it against a real account. What the SDK sends to the server, and when, can be tested without either: `tools/simulator/` runs the headers in a simulated terminal (see `session-lifecycle` and `deal-reporting` below).

## CI and local verification

**"No compiler" is not "nothing can be checked."** Until ci-cd-hardening P13 (2026-09-06) this
repo had no `.github/` at all — no CI, no required check — while being **public, anonymously
clonable, and in the build path of every vendor robot** (audit ledger L-7, cited inside N-17). It
now has both.

**Tier 3 — the full required-checks mirror:**

```bash
bash tools/verify-local.sh
```

It mirrors `.github/workflows/ci.yml`'s aggregator, `required-checks`
(`needs: [sdk-tls-flags, secret-defaults, sdk-behaviour, compiled, commitlint]`): each step there is a
gate here, and it runs **the same script**, not a transcription of it:

| CI job | Local gate | What it defends |
|---|---|---|
| `sdk-tls-flags` | two steps, one script each: `tools/gate-sdk-tls-flags.sh`, then `tools/test-session-lifecycle.sh` | Step 1: `TMKR_INSECURE_TLS_DEBUG` is `#define`d nowhere, and every `IGNORE_CERT` mention sits inside a guard region or a comment. This is the SDK-1/MQL-1 defect: `CWinINetHttpService` once set `INTERNET_FLAG_IGNORE_CERT_CN_INVALID \| _DATE_INVALID` unconditionally, so every request — each carrying the vendor API key and the session token — accepted any CA-issued certificate for any hostname. Step 2: the life of a session, run rather than read, in both dialects (see `session-lifecycle` below). A second *step* of an existing job, so there is no new required context |
| `secret-defaults` | two steps, one script each: `tools/gate-secret-defaults.sh`, then `tools/gate-licence-files.sh` | Step 1: no credential-shaped `input string` default (or `.chr`/`.set` profile value) is non-empty; it scans by **name shape**, not by path, so the next site cannot be added silently. Step 2 (gap 17 B2): `LICENSE` exists and its SHA-256 equals the pin in `tools/licence.sha256`; `THIRD-PARTY-NOTICES.md` and the `Services/CWinINetHttpService.mqh` header both carry the upstream copyright line; every tracked `.mqh` carries the holder line and one SPDX line, `// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception`, in its first 12 lines (`Services/CWinINetHttpService.mqh`, which adapts an MIT-licensed file, must carry `MIT AND Apache-2.0 WITH LLVM-exception` instead, and no other file may; the generated `Core/CSDKErrorCatalog.generated.mqh` is a named, shrink-only exemption: aws owns its generator, and the row must go once the generator emits the line); no tracked file carries the old rights-reserved line; no tracked file but `Core/CSDKConstants.mqh` names the retired staging host. A second *step* of an existing job, so there is no new required context |
| `sdk-behaviour` | five steps, one script each: `tools/test-deal-reporting.sh`, `tools/test-session-continuity.sh`, `tools/test-final-stats.sh`, `tools/test-sdk-identity.sh`, `tools/test-docs.sh` | What the SDK sends and says (each is described below). They ran on a laptop only until #36. `ci-hygiene` is red when a test of the SDK has no step in a required job |
| `compiled` | `tools/gate-compiled.sh` | A changed header was compiled by MetaEditor before it lands (#36): see "The compile check" below. Locally a missing verdict is a NOTE; in CI it is a failure |
| `commitlint` | `tools/commitlint-job.sh`, a byte copy of hub's, with `tools/commitlint.config.cjs` | What lands is conventional: the pull request's title, also with the squash's ` (#N)`, or on a push to `main` the landed commit; never a range. Locally it reads `HEAD`'s message, or the title you pass: `PR_TITLE='fix(ci): …' bash tools/verify-local.sh` |

**The compile check.** MetaEditor is the only MQL compiler. It runs on a private machine, and no job of a
public repository may hold the key to that. So the job `compiled` compiles nothing: it reads a verdict,
a commit status named `MetaEditor compile`, which only somebody who may write to this repository can set.
A change that touches no header needs none. For one that does:

1. Push the branch here.
2. In the private `MQL52026` repository, put the same headers into `Include/themarketrobo` on a branch and open a
   draft pull request. Its check `Compile smoke` compiles the four samples and the framework with them, for
   MetaTrader 4 and 5, and is red on an error or a warning. Every release needs that pull request anyway.
3. When the check has finished, run `task sdk:compiled -- <commit here>` in `MQL52026`, on that branch. It compares the
   two sets of headers, reads the check, and sets the status here.
4. Open the pull request here, or run its failed job again: `gh run rerun <id> --failed`.

A later commit that touches no header keeps the verdict; one that does needs steps 2 and 3 again. For a stranger's
pull request, read the headers first: step 2 sends them to our machine.

There is deliberately **no `sdk-version-consistency` job here**: three of that gate's four assertion
sites (the `CLAUDE.md` claim, `.release-please-manifest.json`, the release tag) live in the wrapper
repo, so a copy here could only check the `#define` against itself. **The wrapper owns version
identity; this repo owns the source invariants.**

**Why both repos run the two source gates.** `mql5-sample-lib` scans the union of both trees through
the `Include/themarketrobo` gitlink — but only on a *wrapper* PR, and only at the sha the pointer
pins. A change merged here reaches this repo's `main`, and every clone of it, before any wrapper PR
exists to look. Two checks over the same code from opposite sides of one gitlink is the point, not
duplication.

**Tier 1–2:** `commit-msg` only, and deliberately no `pre-commit`/`pre-push` — there is nothing for
one to run (no linter, no formatter, no compiler on any laptop's PATH), and a hook that runs nothing
is a hook people learn to bypass.

```bash
bash tools/install-hooks.sh          # wires core.hooksPath -> .githooks
bash tools/install-hooks.sh --check  # report only
```

🚨 **Never enable `extensions.worktreeConfig` in this repo.** It is a submodule, and its shared
config carries `core.worktree` — the only line connecting the modules dir to the checkout. Enabling
the extension revokes the exception that makes `core.worktree` readable from the shared config, git
loses the work tree, and `git status` reports **every tracked file as deleted**, in every worktree
of the submodule at once. (Measured 2026-09-06; recovery is `git config --unset
extensions.worktreeConfig`.) `tools/install-hooks.sh` detects the submodule case and writes
`--local` instead — this is why it is a script and not one `git config` line.

`tools/commit-msg.sh`, `tools/commitlint-job.sh`, `tools/lint-workflows.sh`,
`tools/lib/verify-local-gate0.sh` and `.github/pull_request_template.md` are **byte-identical copies**
of hub's masters; `verify-local.sh`'s `gate0` `cmp`s all five. 🚫 Fix a bug in hub and re-copy — never
in place. The hook takes its types from `tools/commitlint.config.cjs`, the one commitlint config, which
CI's job reads too. The verb also red-proves the hook (a bad subject must be REFUSED), runs
`tools/lint-workflows.sh` (`actionlint` + `zizmor --pedantic` against the shrink-only
`.github/zizmor-baseline.txt`) and runs `ci-hygiene`, `tools/test-ci-hygiene.sh` (#51): the Dependabot
cooldown, the title-reading `commitlint` job, no credential kept after a checkout, a time limit per job,
and the other rows of its header. All three are local-only and labelled as such in its header, and so are
the tests of two gates: `licence-redproof` and `gate-compiled-redproof` (`tools/test-gate-compiled.sh`, which
runs the compile gate on small repositories with a stand-in for GitHub).

The five tests of the job `sdk-behaviour`:

`session-continuity`, `tools/test-session-continuity.sh` (#38, #39): a heartbeat refused with
a 409 or a 5xx is kept and sent again with the change results it carries, a 409 changing only its
sequence number (deleting it made the robot apply a config or symbol change twice), and a session
started before the terminal's first quote gets its server start time at that quote, so
`final_stats` counts its trades.

`final-stats`, `tools/test-final-stats.sh` (T-55b, trade-feature-wave-1 Phase 18): a
structural read of the headers that `POST /robot/end` sends the contract's `{reason, final_stats}`
and that `final_stats.total_trades` is the session's closed-deal count.

`sdk-identity`, `tools/test-sdk-identity.sh` (v1.5.0): `TMKR_SDK_VERSION` is the only place the version is
written (no version-shaped string literal in `Services/`; the WinINet user agent and
`/robot/start`'s top-level `sdk_version` read the define), a started robot shows the server's
`MAGIC_NUMBER_IN_USE` start warning as a user error, the default log level is
`TMKR_LOG_ERROR`, and every macro, function, variable and type of the headers has a name of the
SDK's own (`TMKR…`, `TMR_…`, `SDK…`): the headers are included as text, so a general name could
meet one of the product's. Four functions keep a general name, each with its reason in the test: a
test of the backend's repository reads them by name. The wrapper's required
`sdk-version-consistency` job checks the literal rule again from its side of the gitlink.

`deal-reporting`, `tools/test-deal-reporting.sh` (v1.6.0), **runs** the SDK: `tools/simulator/mql2cpp.py` translates the headers
into C++, `terminal.hpp` stands in for the terminal, and `deal-reporting.cpp` drives a robot against a
test server in both dialects. It holds that a heartbeat without the server's switch is v1.5.0's, byte
for byte, that with it every deal of the robot, and no other trade, is sent until the server
acknowledges it, that the last ones go with the end of the session only when the server says it takes
them there, and that the trades change nothing else the robot sends. It takes about fifteen
seconds and needs `clang++` and `python3` (without them: NOTE).
When the SDK starts to use a terminal function the simulator lacks, `clang++` names it: add it to
`terminal.hpp`.

`docs`, `tools/test-docs.sh`, holds `README.md` and `docs/` to the headers: names and
their values, the `TMR_SDK_DISABLED` switch, every public method in the reference, include paths,
quoted messages, links, and after which times the SDK tries again and gives up. It also refuses a
sentence that makes using the SDK consent to an agreement. **A renamed method, a
changed default or a reworded message is a change of the documents too, in the same commit.**

`licence-redproof`, `tools/test-gate-licence-files.sh`
(gap 17 B2), is a local-only gate: it copies the tree to a scratch repo and breaks one thing at a time — each file the
licence gate requires removed once, each of its rules broken once, its allowed exceptions in both
directions — and demands the gate go red with the right message each time. 🚫 The licence
text is pinned: never edit `LICENSE` without the owner's decision (decision record
`docs/adr/0003-…` in hub) and then `shasum -a 256 LICENSE` into `tools/licence.sha256` in the same
commit. The push trigger in `ci.yml` has no `paths-ignore`, because this gate reads the docs.

**`session-lifecycle` is the other test that runs the SDK, and a step of a required job.** In the same
simulator, whose clocks a case sets, `tools/test-session-lifecycle.sh` takes a robot and an indicator, in
both dialects, through the life of a session against `tools/simulator/server.hpp`, whose answers a case
scripts: a start, heartbeats, a token refresh, a config change of every type, a termination, a clean end,
a restart, a connection lost and found again, and a change to summer time. The same cases cover a start
that waits for a free session or for its connection, a refresh that fails or is refused, the product's own
end, a robot that the terminal stops, time zones, a clock that is wrong or set, an indicator's two copies in
either load order, a file that cannot be deleted, a closed market, a change of the trading account, names in
any language, an address that the terminal does not allow, and DLL imports that are off. It takes ten to
thirty seconds. **A change of
what the SDK sends, or of when it sends it, starts there with a case that fails:** the top of
`tools/simulator/session-lifecycle.cpp` says how to write one.

**Maintenance contract:** any change to `required-checks`'s `needs:` list, or to a mirrored step's
commands, updates `tools/verify-local.sh`'s header, `.github/required-checks.snapshot` and this
section **in the same PR**. Full fleet contract: hub's `.claude/rules/local-verification.md`.

## Directory Map

- `TheMarketRobo_SDK.mqh` — single public include (pulls in everything)
- `TMR_Platform.mqh` — MQL4/MQL5 compatibility layer (sentinels, wrappers, guards)
- `TMR_AutoWire.mqh` — boilerplate-elimination macros for event-handler wiring
- `CTheMarketRobo_Base.mqh` / `CTheMarketRobo_Bot_Base.mqh` — public entry-point classes
- `Core/` — managers + `CSDKContext` (service container) + `CSDKConstants` (the version with its change list, the `TMR_SDK_DISABLED` switch, the defaults) + generated error catalog
- `Services/` — `CHttpService`, `CWinINetHttpService`, `CDataCollectorService`, `Json.mqh` (CJAVal)
- `Models/` — pure data structs (`CConfigField`, `CConfigSchema`, `CSessionSymbol`, `CFinalStats`)
- `Interfaces/` — `IRobotConfig.mqh`, the abstract base for vendor config, and `ITMKR_SymbolGate.mqh`, a robot's own answer to a symbol change (optional)
- `Utils/` — `CSDKLogger`, `CSDKUserErrors`, `CSDK_Events`
- `TMKR_Compat.mqh` — the names of before the 2026 rename, as macros for the new ones; the last include, so that vendor code of any age compiles
- `docs/` — `API_REFERENCE.md`, `MQL4_CROSS_PLATFORM.md`, `STRATEGY_TESTER_GUIDE.md`, integration booklets, schemas

## Detailed guides (`.claude/rules/`)

Path-scoped deep-dives (auto-load when you touch the matching files; also read them directly when relevant):

- **`architecture.md`** — include chain, `CSDKContext` service container + timer loop, HTTP dispatch by product type, event system, indicator session persistence. *(editing `Core/**`, `Services/**`, the public include)*
- **`cross-platform.md`** — `TMR_Platform.mqh` sentinel+guard pattern, 3-layer secure termination, `Sleep()` restriction. *(editing `TMR_Platform.mqh` or any `.mq4`)*
- **`backend-contract.md`** — the 4 `/robot/*` endpoints, `static_fields` schema (`additionalProperties: false`), MQL4-omitted fields, heartbeat/token/product-type invariants. *(editing session/heartbeat/token managers)*

## Naming Conventions

- Classes: `C` prefix (`CTokenManager`, `CSessionSymbol`)
- Interfaces: `I` prefix (`IRobotConfig`) — implemented as classes with pure virtual functions, not `interface` keyword
- Member variables: `m_` prefix (`m_jwt`, `m_session_id`)
- Global variables: `g_` prefix, always `NULL`-initialized
- Input parameters: `Inp` prefix (`InpApiKey`, `InpDepth`)
- SDK log messages: Always prefixed with `"SDK Info: "`, `"SDK Warning: "`, `"SDK Error: "`
- User-facing errors: Shown via `Alert()` through `SDKUserError()` / `SDKUserErrorWithDetails()`

## SDK Integration Tool

The backend (`aws/src/endpoints/common/sdk-integrator/`) provides an automated SDK integration service accessible from the Vendor Portal. It parses vendor MQL source code and produces SDK-integrated output:

- **Template path** (simple indicators): Deterministic code generation, ~200ms, free
- **Deterministic mapper** (large EAs with 30+ inputs): Heuristic-based config schema, instant, free
- **LLM path** (complex indicators, small EAs): AI-powered via Anthropic Claude API for semantic understanding

The tool uses the same SDK patterns documented here. When modifying SDK classes or methods, the integration tool's prompts and validators should also be updated (`aws/src/endpoints/common/sdk-integrator/src/lib/`).

## Key Things to Know

- **Log level for production**: Final products must set `SDK_LOG_ERROR` before `on_init()`. Debug/info logging is for development only. Since v1.5.0 `SDK_LOG_ERROR` is also the default (`Utils/CSDKLogger.mqh`), so a product that sets nothing is quiet; setting it explicitly still matters for a product built against an older SDK.
- **Indicator DLL requirement**: End users must enable "Allow DLL imports" for indicators. Without it
  MetaTrader 5 does not load the indicator (its own line in the Experts log says so, and no SDK code
  runs); MetaTrader 4 starts it, and the SDK names the setting (`TMKR-3010`) and takes it off the chart.
  EAs that
  define `TMKR_NO_WININET` before the include need no DLLs — the macro compiles out
  `CWinINetHttpService.mqh`, so the `wininet.dll` / `kernel32.dll` `#import` blocks never reach the
  binary and the terminal stops reporting the EA as needing DLL imports. Without the macro an EA
  never *calls* those DLLs (it uses `WebRequest()`), but it still ships an import table entry for
  them, which is what made "EAs need no DLLs" false in the compiled product. Indicators must NOT
  define it: `WebRequest()` returns 4014 from indicator context, so WinINet is their only transport
  — `CWinINetHttpService.mqh` `#error`s if it is reached with the macro defined.
- **Config schema**: Only robots have configs. The schema must match the [Robot Config Component Schema](docs/schemas/robot_config_component_schema/README.md) — the Vendor Portal validates it at submission.
- Heartbeat sequence / token refresh / server-side product-type rules → see `.claude/rules/backend-contract.md`.
