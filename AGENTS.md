# Agents

Repo instructions: [CLAUDE.md](CLAUDE.md)

## Quick test commands for agents

All 4 active PR test suites (plus the manual Bombadil and AL property test suites) support `NPR_FEATURE_MODE=off` and `NPR_FEATURE_MODE=on` (uniformly flipping every row in `NPR Feature` and every discovered row in `NPR Feature Flag` to `false` or `true`, with `NPR Get Feature Flags JQ` removed so no further ConfigCat reads occur). Run the narrowest relevant check while iterating, and verify both `off` and `on` before finishing:

| Check | Purpose | Command |
| --- | --- | --- |
| AL compile & official CodeCops | Containerless official `alc` + `AppSourceCop`/`UICop`/`CodeCop` (`--bc 27`/`28`/`29`) | `npm run al:compile -- --bc 27` |
| POS Action JS & feature checks | ESLint, esbuild minify check (`esbuild-wasm@0.21.4`), AL-JS contracts, feature catalog | `npm run pos:check` |
| Re-inject POS Action JS | Sync changed/unbaselined `.js` into `.al` (`-- --all` for all) | `npm run pos:minify:write` |
| POS Action JS unit tests | Pure JS with mocked BC responses (`context` + JSON) | `NPR_FEATURE_MODE=off npm run test:action-unit` |
| POS Action JS integration | Real `.js` + minimal `al-runner` backend (no RapidStart) | `NPR_FEATURE_MODE=off npm run test:action-integration` |
| Playwright POS E2E | Dragonglass + `al-runner` (CRONUS + `PLAYWRIGHT.rapidstart`) | `NPR_FEATURE_MODE=off npm run test:playwright` |
| Bombadil POS fuzzy (manual) | Property-based POS lifecycle fuzzing on `al-runner` (gated to `workflow_dispatch` in CI) | `NPR_FEATURE_MODE=off BOMBADIL_DURATION_SECS=20 npm run test:bombadil` |
| Backend AL unit tests | Full or filtered `backend-tests/` via `al-runner` | `NPR_FEATURE_MODE=off npm run test:backend -- --codeunit <ID>` |
| Backend AL property tests (manual) | Randomized POS invariant fuzzing in `property-tests/` via `al-runner` (gated to `workflow_dispatch` in CI) | `NPR_FEATURE_MODE=off npm run test:property` |

## AL test authoring rules

- **Do not write database rows, isolated storage, or number sequences inside `trigger OnRun()` of a `Subtype = Test` codeunit.** In `al-runner`, any test codeunit whose `OnRun()` can write to a table is placed in the serial carry chain and forces `al-runner` to re-run every higher-ID test codeunit serially on a single thread (measured regression in this repo: ~2.5 min jumping to ~8.5 min). Put shared fixture or feature setup in a normal `Initialize()` helper or test library procedure called from `[Test]` procedures instead.
  - This applies only to `Subtype = Test` codeunits. Resetting in-memory flags like `Initialized := false;` in `OnRun()` is fine, and `Subtype = TestRunner` codeunits (`85663`, `85664`, `85185`, `85187`, `87001`, `87002`) are supposed to run one-time setup in `OnRun()`.

See [README.md](README.md) and [CLAUDE.md](CLAUDE.md) for layout rules, AL conventions, and CI workflow details.
