[Breaking Changes]
- The minimum Go version is now **1.26.7** (was 1.26.0), because
  `gomega`, used only by the tests, requires it from v1.45.1 on. With
  the default `GOTOOLCHAIN=auto`, an older Go downloads a newer
  toolchain by itself. With `GOTOOLCHAIN=local`, install Go 1.26.7 or
  later, or stay on v1.25.1.

[Chores]
- Dependency updates:

| Artifact | Old version | New version | Notes |
|----------|-------------|-------------|-------|
| github.com/go-viper/mapstructure/v2 | v2.5.0 | v2.6.0 | decodes `VCAP_SERVICES`; fixes several panics on unusual input |
| github.com/onsi/gomega | v1.44.0 | v1.47.0 | tests only (#71, #74) |
| golang.org/x/net | v0.63.0 | v0.65.0 | indirect, tests only (#74) |
| golang.org/x/text | v0.44.0 | v0.45.0 | indirect, tests only (#74) |
| github/codeql-action | v4.39.5 | v4.39.7 | CI only (#75) |
| golangci/golangci-lint-action | v9.3.0 | v10.0.0 | CI only (#75) |

- Maintainers: `make changelog-deps` now writes the dependency updates
  as a table, and the GitHub release targets moved to `mk/gh-release.mk`
  (#73). Lint uses `gomodguard_v2` in place of the deprecated
  `gomodguard` (#70).

[Security Updates]
- `golang.org/x/net` v0.65.0 clears the 2 known vulnerabilities in
  v0.63.0 (GO-2026-7051 and GO-2026-7052). This package's own code does
  not import `x/net`; it arrives only through `gomega` in the tests.
