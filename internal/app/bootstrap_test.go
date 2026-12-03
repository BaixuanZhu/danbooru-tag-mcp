package app

import (
	"os"
	"path/filepath"
	"testing"
)

func TestBootstrapEnabled(t *testing.T) {
	// Bootstrap is a package-level var; tests must restore it after mutation
	orig := Bootstrap
	defer func() { Bootstrap = orig }()

	roots := []string{`C:\Temp`, `C:\Users\x\AppData\Local\go-build`}

	tests := []struct {
		name      string
		exe       string
		noBootEnv string
		bootstrap string
		dirs      []string
		want      bool
	}{
		{"normal install location", `C:\Tools\danbooru-tag-mcp\danbooru-tag-mcp.exe`, "", "on", roots, true},
		{"env var disables explicitly", `C:\Tools\app.exe`, "1", "on", roots, false},
		{"blank env var counts as unset", `C:\Tools\app.exe`, "  ", "on", roots, true},
		{"ldflags-injected off (dev build)", `C:\Tools\app.exe`, "", "off", roots, false},
		{"exe under Temp (go run cold cache)", `C:\Temp\go-build123\app.exe`, "", "on", roots, false},
		{"exe under the default go-build root (go run hot cache)", `C:\Users\x\AppData\Local\go-build\65\65e385a9-d\app.exe`, "", "on", roots, false},
		{"exe is a volatile root itself", `C:\Temp`, "", "on", roots, false},
		{"exe locate failure treated as non-volatile", "", "", "on", roots, true},
		{"case-insensitive", `c:\temp\app.exe`, "", "on", []string{`C:\TEMP`}, false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			Bootstrap = tt.bootstrap
			got := bootstrapEnabled(tt.exe, tt.noBootEnv, tt.dirs)
			if got != tt.want {
				t.Errorf("bootstrapEnabled(%q, %q, %q) = %v, want %v", tt.exe, tt.noBootEnv, tt.dirs, got, tt.want)
			}
		})
	}
}

func TestExeInVolatileDir(t *testing.T) {
	dirs := []string{`C:\Temp`, `D:\gotmp`, `D:\gocache`, `C:\Users\x\AppData\Local\go-build`}

	tests := []struct {
		name string
		exe  string
		dirs []string
		want bool
	}{
		{"hot-cache exe under the default go-build root", `C:\Users\x\AppData\Local\go-build\ab\abcdef-d\app.exe`, dirs, true},
		{"cold-cache exe under Temp", `C:\Temp\go-build2853598221\b001\exe\app.exe`, dirs, true},
		{"exe under a custom GOCACHE", `D:\gocache\65\65e385a9-d\app.exe`, dirs, true},
		{"exe under GOTMPDIR", `D:\gotmp\go-build1\b001\exe\app.exe`, dirs, true},
		{"stable install dir", `C:\Tools\danbooru-tag-mcp\danbooru-tag-mcp.exe`, dirs, false},
		{"prefix-trap sibling of the cache root", `C:\Users\x\AppData\Local\go-build2\app.exe`, dirs, false},
		{"empty exe", "", dirs, false},
		{"no roots", `C:\Temp\app.exe`, nil, false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := exeInVolatileDir(tt.exe, tt.dirs); got != tt.want {
				t.Errorf("exeInVolatileDir(%q, %q) = %v, want %v", tt.exe, tt.dirs, got, tt.want)
			}
		})
	}
}

func TestIsUnderDir(t *testing.T) {
	tests := []struct {
		name string
		exe  string
		dir  string
		want bool
	}{
		{"subdirectory", `C:\Temp\go-build1\app.exe`, `C:\Temp`, true},
		{"the dir itself", `C:\Temp`, `C:\Temp`, true},
		{"dir with trailing separator", `C:\Temp\app.exe`, `C:\Temp\`, true},
		{"sibling dir does not count", `C:\TempX\app.exe`, `C:\Temp`, false},
		{"prefix-trap sibling go-build2 does not match go-build", `C:\cache\go-build2\app.exe`, `C:\cache\go-build`, false},
		{"different drive", `D:\Tools\app.exe`, `C:\Temp`, false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := isUnderDir(tt.exe, tt.dir); got != tt.want {
				t.Errorf("isUnderDir(%q, %q) = %v, want %v", tt.exe, tt.dir, got, tt.want)
			}
		})
	}
}

func TestVolatileDirs(t *testing.T) {
	userCache := `C:\Users\x\AppData\Local`
	defaultRoot := filepath.Join(userCache, "go-build")

	tests := []struct {
		name         string
		tempDir      string
		goTmpDir     string
		goCache      string
		userCacheDir string
		want         []string
	}{
		{"all roots in fixed order", `C:\Temp`, `D:\gotmp`, `D:\gocache`, userCache,
			[]string{`C:\Temp`, `D:\gotmp`, `D:\gocache`, defaultRoot}},
		{"GOCACHE=off skips the cache root", `C:\Temp`, `D:\gotmp`, "off", userCache,
			[]string{`C:\Temp`, `D:\gotmp`, defaultRoot}},
		{"GOCACHE=off is case-insensitive", `C:\Temp`, "", " OFF ", userCache,
			[]string{`C:\Temp`, defaultRoot}},
		{"empty values are skipped", `C:\Temp`, "", "", userCache,
			[]string{`C:\Temp`, defaultRoot}},
		{"empty userCacheDir drops the default root", `C:\Temp`, `D:\gotmp`, `D:\gocache`, "",
			[]string{`C:\Temp`, `D:\gotmp`, `D:\gocache`}},
		{"blank tempDir is skipped", "  ", "", "", userCache,
			[]string{defaultRoot}},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := volatileDirs(tt.tempDir, tt.goTmpDir, tt.goCache, tt.userCacheDir)
			if len(got) != len(tt.want) {
				t.Fatalf("volatileDirs(%q, %q, %q, %q) = %q, want %q",
					tt.tempDir, tt.goTmpDir, tt.goCache, tt.userCacheDir, got, tt.want)
			}
			for i := range got {
				if got[i] != tt.want[i] {
					t.Errorf("volatileDirs(...)[%d] = %q, want %q (full: %q)", i, got[i], tt.want[i], got)
				}
			}
		})
	}
}

func TestVolatileDirs_RelativePathExpands(t *testing.T) {
	got := volatileDirs(`C:\Temp`, "", `relative-cache`, "")
	want, err := filepath.Abs("relative-cache")
	if err != nil {
		t.Fatalf("filepath.Abs: %v", err)
	}
	if len(got) != 2 || got[0] != `C:\Temp` || got[1] != want {
		t.Errorf("volatileDirs with a relative GOCACHE = %q, want [%q %q]", got, `C:\Temp`, want)
	}
}

func TestVolatileDirsFromConfig(t *testing.T) {
	userCache := `C:\Users\x\AppData\Local`
	defaultRoot := filepath.Join(userCache, "go-build")

	tests := []struct {
		name         string
		goCacheEnv   string
		goTmpDirEnv  string
		goCacheFile  string
		goTmpDirFile string
		want         []string
	}{
		{"env GOCACHE beats the file entry", `D:\env-cache`, "", `D:\file-cache`, "",
			[]string{`C:\Temp`, `D:\env-cache`, defaultRoot}},
		{"file GOCACHE applies when the env var is empty", "", "", `D:\file-cache`, "",
			[]string{`C:\Temp`, `D:\file-cache`, defaultRoot}},
		{"env GOTMPDIR beats the file entry", "", `D:\env-tmp`, "", `D:\file-tmp`,
			[]string{`C:\Temp`, `D:\env-tmp`, defaultRoot}},
		{"file GOTMPDIR applies when the env var is empty", "", "", "", `D:\file-tmp`,
			[]string{`C:\Temp`, `D:\file-tmp`, defaultRoot}},
		{"neither source set leaves the default root", "", "", "", "",
			[]string{`C:\Temp`, defaultRoot}},
		{"env GOCACHE=off beats a file entry", "off", "", `D:\file-cache`, "",
			[]string{`C:\Temp`, defaultRoot}},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := volatileDirsFromConfig(`C:\Temp`, tt.goCacheEnv, tt.goTmpDirEnv, tt.goCacheFile, tt.goTmpDirFile, userCache)
			if len(got) != len(tt.want) {
				t.Fatalf("volatileDirsFromConfig(...) = %q, want %q", got, tt.want)
			}
			for i := range got {
				if got[i] != tt.want[i] {
					t.Errorf("volatileDirsFromConfig(...)[%d] = %q, want %q (full: %q)", i, got[i], tt.want[i], got)
				}
			}
		})
	}
}

func TestParseGoEnvFile(t *testing.T) {
	tests := []struct {
		name       string
		data       string
		wantCache  string
		wantTmpDir string
	}{
		{"both keys", "GOCACHE=D:\\cache\nGOTMPDIR=D:\\tmp\n", `D:\cache`, `D:\tmp`},
		{"duplicate keys last-wins", "GOCACHE=D:\\a\nGOCACHE=D:\\b\n", `D:\b`, ""},
		{"comment lines are ignored", "# GOCACHE=D:\\nope\nGOCACHE=D:\\real\n", `D:\real`, ""},
		{"malformed lines are skipped", "not a kv line\n=novalue\nGOCACHE=D:\\real\n", `D:\real`, ""},
		{"lowercase keys are skipped", "gocache=D:\\nope\nGOTMPDIR=D:\\tmp\n", "", `D:\tmp`},
		{"CRLF line endings do not leak \\r", "GOCACHE=D:\\cache\r\nGOTMPDIR=D:\\tmp\r\n", `D:\cache`, `D:\tmp`},
		{"values are verbatim", "GOCACHE=D:\\my cache\n", `D:\my cache`, ""},
		{"unrelated keys are ignored", "GOPROXY=https://proxy.example\nGOCACHE=D:\\cache\nGO111MODULE=on\n", `D:\cache`, ""},
		{"empty content", "", "", ""},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			cache, tmpDir := parseGoEnvFile(tt.data)
			if cache != tt.wantCache || tmpDir != tt.wantTmpDir {
				t.Errorf("parseGoEnvFile(%q) = (%q, %q), want (%q, %q)",
					tt.data, cache, tmpDir, tt.wantCache, tt.wantTmpDir)
			}
		})
	}
}

func TestGoEnvFileDirs_ReadsFile(t *testing.T) {
	file := filepath.Join(t.TempDir(), "env")
	if err := os.WriteFile(file, []byte("GOCACHE=D:\\cache\nGOTMPDIR=D:\\tmp\n"), 0o600); err != nil {
		t.Fatalf("write env file: %v", err)
	}
	cache, tmpDir := goEnvFileDirs(file)
	if cache != `D:\cache` || tmpDir != `D:\tmp` {
		t.Errorf("goEnvFileDirs(%q) = (%q, %q), want (%q, %q)", file, cache, tmpDir, `D:\cache`, `D:\tmp`)
	}
}

func TestGoEnvFileDirs_MissingFileYieldsEmpty(t *testing.T) {
	cache, tmpDir := goEnvFileDirs(filepath.Join(t.TempDir(), "does-not-exist"))
	if cache != "" || tmpDir != "" {
		t.Errorf("goEnvFileDirs(missing) = (%q, %q), want empty", cache, tmpDir)
	}
	cache, tmpDir = goEnvFileDirs("")
	if cache != "" || tmpDir != "" {
		t.Errorf("goEnvFileDirs(\"\") = (%q, %q), want empty", cache, tmpDir)
	}
}

func TestGoEnvFilePath(t *testing.T) {
	tests := []struct {
		name          string
		goenv         string
		userConfigDir string
		want          string
	}{
		{"GOENV names the file", `D:\custom\env`, `C:\Users\x\AppData\Roaming`, `D:\custom\env`},
		{"GOENV=off disables the file", "off", `C:\Users\x\AppData\Roaming`, ""},
		{"default is {UserConfigDir}/go/env", "", `C:\Users\x\AppData\Roaming`, filepath.Join(`C:\Users\x\AppData\Roaming`, "go", "env")},
		{"UserConfigDir failure yields no file", "", "", ""},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := goEnvFilePath(tt.goenv, tt.userConfigDir); got != tt.want {
				t.Errorf("goEnvFilePath(%q, %q) = %q, want %q", tt.goenv, tt.userConfigDir, got, tt.want)
			}
		})
	}
}
