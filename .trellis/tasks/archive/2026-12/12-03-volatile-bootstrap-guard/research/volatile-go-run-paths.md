# Research: volatile `go run` paths and the bootstrap guard

Evidence gathered 2026-12-03 on the dev machine (Windows 11, Git Bash,
go1.27.4 windows/amd64). Source analysis: `internal/app/bootstrap.go`,
`internal/env/env.go`, `main.go`.

## The bug shape (ported from the jvm project)

`app.BootstrapEnabled()` currently skips the PATH bootstrap only when the exe
is under `os.TempDir()`. That matched the OLD jvm guard, which polluted the
user PATH with 5 dead `go-build` entries. Root cause there was three layers,
each independently sufficient to miss:

1. **Hot-cache `go run` does not execute from Temp.** Cold cache links into
   `%Temp%\go-build<N>\b001\exe\`; a hot cache executes the cached binary
   directly from `$GOCACHE/<2hex>/<64hex>-d/`. A Temp-only guard misses the
   hot-cache case entirely.
2. **`GOCACHE`/`GOTMPDIR` are empty in the `go run` child process.** Reading
   only `os.Getenv` cannot reconstruct the cache root; the default root must
   be derived as `{os.UserCacheDir()}/go-build`.
3. **`go env -w GOCACHE=...` persists to the go env file, not the
   environment.** The file lives at `%AppData%\go\env` (overridable via the
   `GOENV` env var; `GOENV=off` disables it). A guard that ignores the file
   misses user-customized cache locations (same for `GOTMPDIR`).

## Local probe (this machine, go1.27.4)

Probe program printing `os.Executable()`, `GOCACHE`, `GOTMPDIR`, `os.TempDir()`,
run three times via `go run .` in a fresh module:

| Run  | exe path |
|------|----------|
| 1 (cold) | `C:\Users\ZBXCOM~1\AppData\Local\Temp\go-build2853598221\b001\exe\probe.exe` |
| 2 (hot)  | `C:\Users\zbxComputer\AppData\Local\go-build\65\65e385a9...-d\probe.exe` |
| 3 (hot)  | same as run 2 |

- `GOCACHE env` / `GOTMPDIR env` printed **empty** in all runs (layer 2 confirmed).
- `os.TempDir()` returns the 8.3 short form `ZBXCOM~1`; `os.Executable()`
  returns the long form — the existing `longPathName` normalization already
  handles this and must be reused for the new roots.
- `go env GOCACHE` = `C:\Users\zbxComputer\AppData\Local\go-build` (default
  root = `{os.UserCacheDir()}\go-build`).
- `go env GOENV` = `C:\Users\zbxComputer\AppData\Roaming\go\env` (=
  `{os.UserConfigDir()}\go\env`); the file exists but sets no
  GOCACHE/GOTMPDIR here (only GO111MODULE/GOPROXY/GOSUMDB).
- Current user PATH (`HKCU\Environment`) has **no** go-build/Temp entries —
  no live pollution yet.

Applying the current `bootstrapEnabled` to the hot-cache path: not under Temp
→ bootstrap proceeds → `env.EnsureUserPath()` would append
`...\Local\go-build\65\65e385a9...-d` to the user PATH. Bug confirmed by
inspection; do NOT run `go run .` in this repo without
`DANBOORU_MCP_NO_BOOTSTRAP=1` until the fix lands.

## Entry-point audit (this repo)

- `env.EnsureUserPath()` is the ONLY persistent-path write in the Go code,
  called once from `main.go:44`, gated by `app.BootstrapEnabled()`.
- No doctor/init-style side paths exist (contrast jvm, which needed the guard
  in three places). `upgrade` replaces the exe in place and writes no
  PATH/registry; the `HKCU\Software\danbooru-tag-mcp\InstallDir` value is
  written by the installers only, never by the exe.
- Therefore fixing `BootstrapEnabled` itself closes the whole surface.

## Contract to port (jvm commit `e76de34`)

Reference repo: `D:\code\jvm` — spec `.trellis/spec/backend/bootstrap-guard.md`,
implementation `internal/app/bootstrap.go` (~200 lines, pure functions +
table tests).

- Volatile root set = Temp + GOTMPDIR + GOCACHE + default
  `{UserCacheDir}/go-build`.
- Value precedence mirrors Go's `cfg.Getenv`: **process env (non-empty) > go
  env file > built-in default**. `GOCACHE=off` skips the cache root.
- go env file: `KEY=VALUE` lines, `#` comments, duplicate keys last-wins.
  (For a defensive guard, skip malformed lines instead of failing — Go's own
  loader errors on them, but a guard must never crash the bootstrap decision.)
- Containment test: `e == d || HasPrefix(e, d+`\`)` after normalization
  (8.3 expansion + Clean + lowercase) — already implemented here as
  `isUnderTemp`/`normalizePath`; generalize the root argument.
- Keep the location check independent of the on/off switches
  (`DANBOORU_MCP_NO_BOOTSTRAP`, ldflags `Bootstrap=off`): position decides
  volatility, switches decide eagerness. (jvm lesson: explicit repair commands
  must not inherit the auto switch; this repo has no such commands today, but
  keep the two predicates separate anyway.)

## jvm integration pattern (cases 27g-27j) and what ports here

jvm's `scripts/integration-test.sh` proves the fix end-to-end; the mechanics
worth mirroring:

- `user_path_raw()`: `powershell -NoProfile -Command "(Get-Item
  'HKCU:\Environment').GetValue('Path','', 'DoNotExpandEnvironmentNames')"` —
  the raw REG_EXPAND_SZ value, no expansion, safe to grep.
- `assert_path_absent <desc> <needle>`: case-insensitive substring check,
  hard-fails the script.
- 27g: `JVM_NO_BOOTSTRAP= go run . version` twice (per-command emptying of
  the globally exported guard var; first run cold-cache/Temp, second
  hot-cache/go-build), then assert the user PATH contains no `go-build`.
- 27h: `GOENV=<tmp env file with GOCACHE=<tmp cache>>` + two `go run` rounds,
  assert no `<tmp cache>` entry. Exercises the go-env-file layer for real.
- 27i/27j: jvm-only side commands (`init --install`, `doctor --fix`) — **do
  not port** (this repo has no side-path write entry points).
- `assert_profile_absent`: **does not port** (this repo never writes shell
  profiles).

Port notes for this repo's `scripts/integration-test.sh`:

- The script exports `DANBOORU_MCP_NO_BOOTSTRAP=1` globally (hard isolation);
  the new section empties it per command (`DANBOORU_MCP_NO_BOOTSTRAP=`) to
  let the bootstrap decision actually run, same as jvm.
- The section exercises `go run` from source; it does not touch the built exe
  under test and is independent of the MCP stdio session — place it after the
  MCP assertions.
- Accepted risk (same as jvm): if the guard regresses, the hot-cache run
  writes the go-build path into the real user PATH BEFORE the assertion
  fails. CI runner is disposable; the script header must warn local runners
  to back up PATH first.
- Negative control (proves the test tests something): with the fix reverted,
  the new section must fail; perform once during development with a PATH
  snapshot/restore, record the outcome in the task.
- No positive control (a stable-dir exe writing PATH would need registry
  cleanup); the stable-dir bootstrap behavior stays pinned by unit tests.
- Conventions: English-only comments/echoes, LF line endings (`.gitattributes`),
  `set -euo pipefail` compatible.

## Out of scope (considered, rejected)

- Guarding `upgrade` against a volatile exe: it persists nothing, and a
  self-replaced cache binary is harmless (next `go run` rebuilds anyway).
- Shell profile / startup-folder persistence: this project never writes them.
