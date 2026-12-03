# Verification record — volatile bootstrap guard

Date: 2026-12-03. Machine: Windows 11 (22631), Git Bash, go1.27.4
windows/amd64, default GOCACHE (`%LocalAppData%\go-build`), go env file
present but without GOCACHE/GOTMPDIR overrides.

## Positive run (fixed guard)

`make integration` (build + full online smoke + new bootstrap-guard section):

- All 50 MCP assertions green against the live API.
- Guard section green:
  - `ok user PATH has no go-build entry after go run (cold+hot cache)`
  - `ok user PATH has no custom GOCACHE entry after go run`
- User PATH (`HKCU\Environment`, raw `DoNotExpandEnvironmentNames` read)
  byte-identical before/after the run (27 entries, 0 go-build entries at
  baseline and after).

## Negative control (guard fix temporarily reverted)

Procedure: PATH snapshot taken (raw value + value kind ExpandString recorded);
`internal/app/bootstrap.go` replaced with the HEAD (pre-fix, Temp-only) version;
`bash scripts/integration-test.sh` run against the already-built dist exe.

Result — the section detects the bug class exactly as designed:

- MCP section green again (unrelated to the guard).
- Guard section FAILED at Case A, script exit 1:
  `[integration] FAIL user PATH has no go-build entry after go run (cold+hot cache) (user PATH contains: go-build)`
- The hot-cache `go run . version` had appended exactly one entry to the real
  user PATH: `C:\Users\zbxComputer\AppData\Local\go-build\7c\7c5cb35006a9f29c93ca7f3ae4bdc5b441c6a78dfaddc67df9b07e194b63c5c6-d`
  — the precise dead-link shape this task eliminates.
- PATH restored from the snapshot (`Set-ItemProperty ... -Type ExpandString`),
  verified byte-identical to baseline; fixed `bootstrap.go` re-applied;
  `go test ./internal/app/` green; final PATH read clean.

Case B (go-env-file GOCACHE layer) did not execute in the control run because
`set -e` aborts at the Case A failure. Its regression-catching power was
established during trellis-check: the original `mktemp -d` placement resolved
into the system Temp dir (vacuous — the pre-fix guard would also skip it) and
was moved to a repo-local `.guard-tmp.*` dir outside every volatile root.

## Conclusion

All PRD acceptance criteria are met. The integration section is a real
end-to-end detector for this bug class, not a vacuous assertion.
