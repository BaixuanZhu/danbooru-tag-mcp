# Bootstrap Guard Guidelines

> Contract for the volatile-path guard that decides whether startup may
> register the exe directory into the user PATH (task
> 12-03-volatile-bootstrap-guard; ported from the jvm project's `e76de34`
> after the same bug class was confirmed here by probe). Domain summary lives
> in AGENTS.md ("Bootstrap guards"); this file carries the engineering
> contract.

---

## Scenario: volatile-path guard for the PATH bootstrap

### 1. Scope / Trigger

Any change to `internal/app/bootstrap.go`, any NEW code path that persists
the exe path (or any path) into user-level state (registry, shell profile,
shortcuts, autostart), and any Go toolchain upgrade that could change where
`go run` executes from. The single existing write entry point is
`env.EnsureUserPath()` (registry `HKCU\Environment\PATH`), called once from
`main.go` behind `app.BootstrapEnabled()`; every future writer must reuse the
same gate.

Why it exists: a hot-cache `go run` executes the exe straight from the build
cache (`{UserCacheDir}\go-build\<2hex>\<hash>-d\`), NOT from Temp — a
Temp-only guard registers that ephemeral dir into PATH, where it becomes a
dead link once Go cleans the cache (jvm shipped 5 such entries before its
fix).

### 2. Signatures

```go
// internal/app — the only gate the startup flow consults
func BootstrapEnabled() bool

// pure cores (explicit params, table-driven tests; no globals but Bootstrap)
func bootstrapEnabled(exe, noBootEnv string, dirs []string) bool
func exeInVolatileDir(exe string, dirs []string) bool
func volatileDirsFromConfig(tempDir, goCacheEnv, goTmpDirEnv,
    goCacheFile, goTmpDirFile, userCacheDir string) []string
func volatileDirs(tempDir, goTmpDir, goCache, userCacheDir string) []string
func goEnvFilePath(goenv, userConfigDir string) string
func parseGoEnvFile(data string) (goCache, goTmpDir string)
func isUnderDir(exe, dir string) bool

// impure edges (the only places that read the real environment)
func currentVolatileDirs() []string // env vars + go env file + os defaults
func goEnvFile() string
func goEnvFileDirs(file string) (goCache, goTmpDir string)
```

### 3. Contracts

- Volatile root set = `os.TempDir()` + `GOTMPDIR` + `GOCACHE` + the default
  build-cache root `{os.UserCacheDir()}/go-build` (always joined when
  UserCacheDir resolves — the `go run` child sees `GOCACHE` empty, so the
  default must be derived, not read).
- Value precedence mirrors Go's `cfg.Getenv`: non-empty process env var >
  go env file entry > built-in default. `GOCACHE=off` (case-insensitive,
  trimmed) skips the cache root; `GOENV=off` disables the file.
- The go env file is located per Go's rules: `GOENV` env var names it,
  default `{os.UserConfigDir()}/go/env`. Parsing: `KEY=VALUE` lines whose
  key starts with A-Z (skips `#` comments, blanks, malformed lines),
  duplicate keys last-wins, values verbatim, trailing `\r` cut. Deliberate
  deviation from Go's own loader: malformed lines are SKIPPED, never an
  error — a guard must not fail the bootstrap decision on a bad file.
- Location predicate (`exeInVolatileDir`) is separate from the on/off
  switches (`DANBOORU_MCP_NO_BOOTSTRAP`, ldflags `Bootstrap`): position
  decides volatility, switches decide eagerness. Keep them independent so a
  future explicit repair command can reuse the location check without
  inheriting the auto switches.
- Path comparison: best-effort 8.3 long-name expansion (`GetLongPathName`),
  `filepath.Clean`, lowercase; containment is `e == d || HasPrefix(e, d+"\\")`
  (the separator suffix keeps `go-build2` from matching `go-build`).

### 4. Validation & Error Matrix

- `os.Executable()` fails (exe = "") -> bootstrap proceeds (never block on a
  locate failure)
- `os.UserCacheDir()` / `os.UserConfigDir()` fails -> that root / the file
  default is dropped, the rest still apply
- go env file missing / unreadable / garbage -> empty values, decision
  unaffected
- relative `GOCACHE` value -> `filepath.Abs` expansion; expansion failure
  skips the entry
- blank / whitespace-only env or file value -> treated as unset (falls
  through to the next precedence tier)

### 5. Good/Base/Bad Cases

- Good: exe under a stable dir (`%LOCALAPPDATA%\Programs\...`, `dist\`,
  `go install` bin) -> bootstrap registers PATH as before.
- Base (the regression case): hot-cache `go run` exe under
  `{UserCacheDir}\go-build\...-d` -> skipped; also skipped via env-var
  GOCACHE, go-env-file GOCACHE, and GOTMPDIR variants.
- Bad (must never bootstrap): prefix-trap sibling (`...\go-build2\...` is
  NOT under `...\go-build`), 8.3 short-name Temp form vs long exe form.

### 6. Tests Required

- `internal/app/bootstrap_test.go` tables (pure params, no real env):
  hot-cache default-root regression, env-beats-file precedence for both
  keys, `GOCACHE=off` / `GOENV=off`, duplicate keys last-wins, comments,
  malformed lines, CRLF, relative-path expansion, prefix trap, empty exe,
  stable-dir-still-bootstraps. Assertion point: the boolean / root set,
  never the registry.
- `scripts/integration-test.sh` bootstrap-guard section (after the MCP
  assertions): Case A runs `DANBOORU_MCP_NO_BOOTSTRAP= go run . version`
  twice (cold then hot cache) and asserts the RAW registry user PATH
  (`GetValue(..., 'DoNotExpandEnvironmentNames')`) has no `go-build` entry;
  Case B repeats with `GOENV` pointing at a repo-local temp env file
  (`.guard-tmp.*`, NOT `mktemp -d` — that resolves into Temp and makes the
  case vacuous) setting a custom `GOCACHE`, asserting the temp basename is
  absent. Needles matched with `grep -qiF` (literal, not regex).
- Negative control (run once per guard change, with a PATH snapshot):
  revert the fix, the section MUST fail; restore PATH afterwards. Record the
  outcome in the task (see 12-03's verification.md).

### 7. Wrong vs Correct

#### Wrong

```go
// Temp-only guard: misses the hot-cache go run entirely
return !isUnderTemp(exe, os.TempDir())
// ...and reading only os.Getenv("GOCACHE"): empty in the go run child,
// blind to go env -w persistence
```

#### Correct

```go
// derive the full root set: env var > go env file > default
return volatileDirsFromConfig(os.TempDir(),
    os.Getenv("GOCACHE"), os.Getenv("GOTMPDIR"),
    goCacheFile, goTmpDirFile, userCacheDir)
```

#### Wrong (test)

```bash
GUARD_TMP="$(mktemp -d)"   # resolves into the system Temp dir: the
                           # pre-fix guard skips it too — vacuous case
```

#### Correct (test)

```bash
GUARD_TMP="$(mktemp -d "$PWD/.guard-tmp.XXXXXX")"  # outside every volatile root
```
