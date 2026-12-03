# Bootstrap guard covers volatile Go build paths

## Goal

Stop the startup bootstrap from registering an ephemeral Go build-cache path
into the user PATH when the exe runs from a hot-cache `go run` (or any
volatile location beyond the system Temp dir). Port the jvm `e76de34`
volatile-path guard contract to this repo.

## Background (confirmed facts)

- `app.BootstrapEnabled()` (`internal/app/bootstrap.go:20`) gates the only
  persistent-path write in the repo: `env.EnsureUserPath()` at `main.go:44`
  (writes the exe dir to `HKCU\Environment\PATH`). No other write entry
  points exist (no doctor/init side paths; `upgrade` persists nothing).
- The guard currently checks only `os.TempDir()`. Verified on go1.27.4: a
  hot-cache `go run` executes the exe from `$GOCACHE/<2hex>/<hash>-d/`
  (default `C:\Users\<user>\AppData\Local\go-build`), NOT from Temp — the
  guard misses it and the bootstrap would persist a build-cache path that
  becomes a dead PATH entry once Go cleans the cache.
- In the `go run` child, `GOCACHE`/`GOTMPDIR` env vars are empty, and
  `go env -w` persists to the go env file (`%AppData%\go\env`), not the
  environment — both must be consulted explicitly.
- The existing normalization (8.3 short-name expansion via GetLongPathName,
  Clean, lowercase) and containment test (`e == d || HasPrefix(e, d+"\\")`)
  already handle the Windows path traps and are reused.
- Full evidence: `research/volatile-go-run-paths.md` (probe outputs, jvm
  contract pointer). Dev-loop note: `make build` injects `Bootstrap=off`, so
  only non-Makefile invocations (`go run`, plain `go build` into a temp
  location) are exposed — exactly what external contributors do.
- `scripts/integration-test.sh` currently has no PATH assertions and exports
  `DANBOORU_MCP_NO_BOOTSTRAP=1` globally. jvm's integration script already
  proves this fix class end-to-end (its cases 27g/27h: cold/hot `go run` and
  a custom `GOENV`+`GOCACHE`, asserting the raw registry user PATH stays
  clean); its 27i/27j and profile assertions cover jvm-only surface and do
  not port.

## Requirements

- R1. The bootstrap decision treats the exe as volatile when it lives under
  ANY of these roots:
  - `os.TempDir()` (existing behavior, kept);
  - `GOTMPDIR` (process env, then go env file);
  - `GOCACHE` (process env, then go env file, then the default
    `{os.UserCacheDir()}/go-build`); the value `off` skips the cache root;
  - the go env file itself is located per Go's rules: `GOENV` env var names
    it, default `{os.UserConfigDir()}/go/env`, `GOENV=off` disables it.
- R2. Value precedence mirrors Go's `cfg.Getenv`: non-empty process env var >
  go env file entry > built-in default. Env file parsing: `KEY=VALUE` lines,
  `#` comments, duplicate keys last-wins, malformed lines skipped (a guard
  must never fail the bootstrap decision on a bad file).
- R3. Every root comparison reuses the existing normalization + containment
  test (8.3 expansion, Clean, case-insensitive, separator-suffixed prefix
  match so `go-build2` does not match `go-build`).
- R4. The location check stays independent of the on/off switches
  (`DANBOORU_MCP_NO_BOOTSTRAP`, ldflags `Bootstrap=off`): position decides
  volatility, switches decide eagerness — two separate predicates.
- R5. `app.BootstrapEnabled()` remains the single bootstrap gate; no new
  persistent-state write entry points are introduced.
- R6. Tests extend `internal/app/bootstrap_test.go` table-driven style (pure
  functions, explicit params — repo convention), covering at least: hot-cache
  go-build path under the default root (the regression case), env-var GOCACHE,
  go-env-file GOCACHE (incl. `GOENV` override and `GOENV=off`), `GOCACHE=off`,
  GOTMPDIR via env and file, duplicate env-file keys last-wins, comment
  lines, malformed lines skipped, prefix-trap sibling dir, and the unchanged
  stable-dir behavior (a normal install dir still bootstraps).
- R7. AGENTS.md "Bootstrap guards" paragraph is updated to the new root set
  (terse English, same style).
- R8. `scripts/integration-test.sh` gains a bootstrap-guard section after the
  MCP assertions, mirroring jvm 27g/27h: (a) `go run . version` twice with
  `DANBOORU_MCP_NO_BOOTSTRAP` emptied per command (cold then hot cache),
  asserting the raw registry user PATH (`DoNotExpandEnvironmentNames`) has no
  `go-build` entry; (b) the same two runs with `GOENV` pointing at a temp env
  file that sets a custom `GOCACHE`, asserting no custom-cache entry. Command
  output is captured and printed on failure; the temp dir is trap-cleaned.
  The header comment documents the local-run caveat (a guard regression
  writes PATH before the assertion fires — back up PATH first). English-only,
  LF endings, `set -euo pipefail` compatible. No profile assertions and no
  27i/27j-style side-command cases (this repo has neither surface).

## Acceptance Criteria

- [ ] `go test ./internal/app/ -run Bootstrap -v` green with the new cases;
      `go vet ./...` and `go test ./...` green.
- [ ] Manual (post-fix, no `DANBOORU_MCP_NO_BOOTSTRAP`): `go run . version`
      twice from the repo root — neither run adds a PATH entry; user PATH in
      `HKCU\Environment` is unchanged afterwards.
- [ ] Manual: with `go env -w GOCACHE=<custom-dir>` and a hot-cache run from
      that cache, no PATH entry is added (restore the go env file after).
- [ ] An exe in a stable directory still bootstraps (unit-pinned; the
      installed/NSIS flow is unaffected).
- [ ] `make integration` is green including the new bootstrap-guard section
      (locally; the weekly CI job picks it up automatically).
- [ ] Negative control performed once during development and recorded in the
      task: with the guard fix temporarily reverted (PATH snapshot taken
      first), the new integration section FAILS as designed; PATH is restored
      from the snapshot afterwards. This is the proof that the integration
      test actually detects the bug class.

## Out of Scope

- Guarding `upgrade` against volatile exe locations (it persists nothing; a
  self-replaced cache binary is harmless).
- Shell profile / startup-folder / shortcut persistence (this project never
  writes them).
- Fixing other repos (jvm already fixed in `e76de34`).

## Key Decisions

- Port the full jvm three-layer contract instead of a minimal
  "add default go-build root" patch: each layer was a real-world miss in jvm,
  and the user's problem statement defines done as "no same-class bug".
- Lightweight task: PRD-only, no design.md/implement.md (single-package
  change behind one existing gate, plus one script section).
- Integration verification mirrors jvm 27g/27h exactly (real `go run`, real
  registry read) rather than inventing a new harness; the negative control
  (revert fix → section fails → restore PATH) is part of acceptance, per the
  user's requirement that the fix be proven by the integration test.

## Artifact Status

- `prd.md` — this file (converged).
- `research/volatile-go-run-paths.md` — probe evidence + ported contract.
- `implement.jsonl` / `check.jsonl` — curated.
