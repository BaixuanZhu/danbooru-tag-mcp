package app

import (
	"os"
	"path/filepath"
	"strings"
	"syscall"
)

// Bootstrap controls whether startup performs the silent bootstrap
// (registering the exe directory into the user PATH).
// Source default "on": binaries from plain go build / go install behave like
// release builds. Local dev builds get -X danbooru-tag-mcp/internal/app.Bootstrap=off
// injected by the Makefile so dist/ artifacts do not pollute the system
// environment (an ldflags-injected var, same convention as Version).
var Bootstrap = "on"

// BootstrapEnabled reports whether this run should perform the startup
// bootstrap (called from the main startup flow). The volatile root set covers
// the system Temp dir, GOTMPDIR, GOCACHE, the default build-cache root
// {os.UserCacheDir()}/go-build and any directory pinned through the go env
// file (go env -w) — the three places a go run exe can execute from: cold
// cache (Temp), hot cache (build-cache -d dir) and persisted custom config.
func BootstrapEnabled() bool {
	return bootstrapEnabled(currentExe(), os.Getenv("DANBOORU_MCP_NO_BOOTSTRAP"), currentVolatileDirs())
}

// bootstrapEnabled is the bootstrap decision logic. Any hit disables it:
//  1. DANBOORU_MCP_NO_BOOTSTRAP env var non-empty (explicit switch, any build)
//  2. Bootstrap=off injected via ldflags (make build dev artifacts)
//  3. The exe itself lives under a volatile root (go run cold-cache
//     Temp\go-build<N>, hot-cache build-cache -d dir, or a GOTMPDIR / GOCACHE
//     / go-env-file location) — registering an ephemeral location into PATH
//     is guaranteed to become a dead link
//
// Takes explicit params instead of reading globals (except the Bootstrap var,
// same convention as Version) for table-driven tests. The location check
// stays separate from the on/off switches: position decides volatility, the
// switches decide eagerness.
func bootstrapEnabled(exe, noBootEnv string, dirs []string) bool {
	if strings.TrimSpace(noBootEnv) != "" {
		return false
	}
	if Bootstrap == "off" {
		return false
	}
	if exe == "" {
		return true
	}
	return !exeInVolatileDir(exe, dirs)
}

// exeInVolatileDir reports whether exe sits under any volatile root (an empty
// exe counts as no, matching "locate failure does not block"). Pure path
// comparison over explicit params for table-driven tests.
func exeInVolatileDir(exe string, dirs []string) bool {
	if exe == "" {
		return false
	}
	for _, dir := range dirs {
		if isUnderDir(exe, dir) {
			return true
		}
	}
	return false
}

// currentExe returns the running exe's path; "" on failure (never blocks the
// bootstrap decision).
func currentExe() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	return exe
}

// currentVolatileDirs gathers the volatile roots for this run. It is the only
// place that reads the real environment, keeping the decision core pure.
// GOCACHE / GOTMPDIR resolve with Go's own precedence (non-empty process env
// var > go env file entry > built-in default): a hot-cache go run child sees
// both env vars empty, and go env -w persists to the file rather than the
// environment, so both sources must be consulted explicitly.
func currentVolatileDirs() []string {
	goCacheFile, goTmpDirFile := goEnvFileDirs(goEnvFile())
	userCacheDir, err := os.UserCacheDir()
	if err != nil {
		userCacheDir = "" // only the default cache root is skipped on failure
	}
	return volatileDirsFromConfig(os.TempDir(),
		os.Getenv("GOCACHE"), os.Getenv("GOTMPDIR"),
		goCacheFile, goTmpDirFile, userCacheDir)
}

// volatileDirsFromConfig merges the two GOCACHE / GOTMPDIR sources with Go's
// precedence — a non-empty process env var beats the go env file entry — and
// hands the result to volatileDirs. All values arrive as explicit params so
// the precedence is table-testable without touching the real environment.
func volatileDirsFromConfig(tempDir, goCacheEnv, goTmpDirEnv, goCacheFile, goTmpDirFile, userCacheDir string) []string {
	goCache := goCacheEnv
	if goCache == "" {
		goCache = goCacheFile
	}
	goTmpDir := goTmpDirEnv
	if goTmpDir == "" {
		goTmpDir = goTmpDirFile
	}
	return volatileDirs(tempDir, goTmpDir, goCache, userCacheDir)
}

// volatileDirs assembles the roots an exe must not bootstrap from: the system
// Temp dir, GOTMPDIR, GOCACHE and the default build-cache root
// {UserCacheDir}/go-build. Collection rules:
//   - blank after TrimSpace is skipped
//   - GOCACHE "off" (case-insensitive) is skipped — it disables the build
//     cache, it is not a directory
//   - relative paths expand via filepath.Abs against the current working
//     directory; expansion failure skips the entry
//   - an empty userCacheDir (lookup failure) drops the default cache root
//
// The default cache root joins whenever UserCacheDir is available: a hot-cache
// go run executes the cached exe straight from that root while the child
// process sees an empty GOCACHE env var, so the root must be derived rather
// than read. The order is fixed (Temp, GOTMPDIR, GOCACHE, default cache
// root); duplicates are harmless.
func volatileDirs(tempDir, goTmpDir, goCache, userCacheDir string) []string {
	candidates := []string{tempDir, goTmpDir}
	if !strings.EqualFold(strings.TrimSpace(goCache), "off") {
		candidates = append(candidates, goCache)
	}
	if uc := strings.TrimSpace(userCacheDir); uc != "" {
		candidates = append(candidates, filepath.Join(uc, "go-build"))
	}
	dirs := make([]string, 0, len(candidates))
	for _, dir := range candidates {
		dir = strings.TrimSpace(dir)
		if dir == "" {
			continue
		}
		if !filepath.IsAbs(dir) {
			abs, err := filepath.Abs(dir)
			if err != nil {
				continue
			}
			dir = abs
		}
		dirs = append(dirs, dir)
	}
	return dirs
}

// goEnvFile locates the user go env file per Go's rules: a non-empty GOENV
// env var names it, GOENV=off disables it, otherwise it defaults to
// {os.UserConfigDir()}/go/env (%AppData%\go\env on Windows — UserConfigDir,
// not UserCacheDir's %LocalAppData%).
func goEnvFile() string {
	dir, err := os.UserConfigDir()
	if err != nil {
		dir = ""
	}
	return goEnvFilePath(os.Getenv("GOENV"), dir)
}

// goEnvFilePath is the pure core of goEnvFile (explicit params for
// table-driven tests).
func goEnvFilePath(goenv, userConfigDir string) string {
	if goenv != "" {
		if goenv == "off" {
			return ""
		}
		return goenv
	}
	if userConfigDir == "" {
		return ""
	}
	return filepath.Join(userConfigDir, "go", "env")
}

// goEnvFileDirs reads GOCACHE / GOTMPDIR from the go env file (go env -w
// persists there, not into the environment). A missing or unreadable file
// yields empty values — the guard must never fail the bootstrap decision on
// a bad file.
func goEnvFileDirs(file string) (goCache, goTmpDir string) {
	if file == "" {
		return "", ""
	}
	data, err := os.ReadFile(file)
	if err != nil {
		return "", ""
	}
	return parseGoEnvFile(string(data))
}

// parseGoEnvFile parses go env file content defensively: KEY=VALUE lines
// whose key starts with A-Z (which skips '#' comments, blank and otherwise
// malformed lines), duplicate keys last-wins, values verbatim (no quote
// stripping, no variable expansion). Go's own loader errors on malformed
// lines and duplicates; a guard must never fail the bootstrap decision on a
// bad file, so it skips/overrides instead. A trailing \r is cut so a
// hand-edited CRLF file does not leak it into paths.
func parseGoEnvFile(data string) (goCache, goTmpDir string) {
	for _, line := range strings.Split(data, "\n") {
		line = strings.TrimSuffix(line, "\r")
		key, value, ok := strings.Cut(line, "=")
		if !ok || key == "" || key[0] < 'A' || key[0] > 'Z' {
			continue
		}
		switch key {
		case "GOCACHE":
			goCache = value
		case "GOTMPDIR":
			goTmpDir = value
		}
	}
	return goCache, goTmpDir
}

// isUnderDir reports whether exe is located under dir (dir itself counts).
// Both sides are normalized first (8.3 long-name expansion + Clean +
// lowercase); the separator-suffixed prefix test keeps a sibling like
// go-build2 from matching go-build. Takes explicit params for table-driven
// tests.
func isUnderDir(exe, dir string) bool {
	e := normalizePath(exe)
	d := normalizePath(dir)
	return e == d || strings.HasPrefix(e, d+`\`)
}

// normalizePath normalizes a Windows path for comparison: best-effort 8.3
// short-name expansion + Clean + lowercase. If expansion fails (path does not
// exist), falls back to the Clean+lowercase original (comparison may still
// mismatch; the caller handles the fallout).
func normalizePath(p string) string {
	if lp := longPathName(p); lp != "" {
		p = lp
	}
	return strings.ToLower(filepath.Clean(p))
}

// longPathName calls Win32 GetLongPathName to expand 8.3 short names
// (e.g. ZBXCOM~1 -> zbxComputer). os.TempDir() may return the short form while
// os.Executable() returns the long form (or vice versa); comparing without
// expansion mismatches. Returns "" on failure (path does not exist etc.),
// and the caller falls back to the original value.
func longPathName(p string) string {
	p16, err := syscall.UTF16PtrFromString(p)
	if err != nil {
		return ""
	}
	buf := make([]uint16, 4096)
	n, err := syscall.GetLongPathName(p16, &buf[0], uint32(len(buf)))
	if err != nil || n == 0 || int(n) > len(buf) {
		return ""
	}
	return syscall.UTF16ToString(buf[:n])
}
