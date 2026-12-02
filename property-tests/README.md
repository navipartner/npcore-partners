# NP Retail AL Property Tests (`property-tests/`)

Standalone Business Central AL test app (`NP Retail Property Tests`, object IDs `87000..87999`) for randomized, seed-reproducible property-based testing via `al-runner`.

Unlike example-based unit tests in `backend-tests/`, each test here generates dozens of randomized setups and action sequences per run and checks invariants that must hold across every reachable state.

---

## Core Contributor Rule: User-Reachable States and Actions Only

**Every property test in this app must only create states and run operations that a real user can reach through BC Pages or POS Actions.**

Do not write tests that poke raw table columns mid-transaction or bypass validation triggers just to provoke a crash. If a customer destroys data through an unvalidated RapidStart import or direct table write, that is out of scope here. Property tests must surface real product bugs that users can actually hit, so every failure stays high-signal and actionable.

Follow these three rules when writing or extending any test:

### 1. Mid-transaction mutations: user-invokable actions only
- **POS sales:** Never assign fields directly on `NPR POS Sale` or `NPR POS Sale Line` during an active sale. Drive every mutation through real POS Action backend codeunits inside `NPR Prop POS Action Exec` (`87014`), which executes each action in a transactional `Codeunit.Run()` boundary.
- **Back-office BC documents/cards:** Drive mutations through `TestPage` or through the exact page-action procedures and validated page-editable fields exposed to users.
- **No internal shortcuts:** Do not call internal recalculation or state-mutation helpers directly as a fuzzed "user action" unless a real button or action invokes them.

### 2. Setup and configuration fuzzing: page-editable fields via `Validate()` + `Insert(true)` / `Modify(true)`
- **Check the actual Page first:** Before fuzzing a setup or discount field, verify that the field is exposed, visible, and editable on the corresponding BC / NP Retail card or subpage (including conditional visibility such as `Lot = false` for `Min. Quantity` / `Max. Quantity` on `NPR Mixed Discount`, or `Disc. Store Group Code` instead of hidden `Location Code` on `NPR Campaign Discount`).
- **Always validate and trigger:** Use `Rec.Validate(Field, Value)` with `Insert(true)` and `Modify(true)`. Never use raw `:=` + `Insert(false)` / `Modify(false)` to smuggle values past `OnValidate`, `MinValue`/`MaxValue`, or table relations.
- **Follow real card lifecycles:** Create headers in their initial status (`Pending`, `Await`, or `Draft`), insert validated lines/levels (letting `OnInsert` / `OnModify` populate read-only synced fields like line `Status` and dates), and then activate via `Header.Validate(Status, Header.Status::Active); Header.Modify(true);`.
- **Standard BC Price Lists:** Always create a real `Price List Header` + `Price List Line` and activate them through `Validate(Status, Status::Active)` (see `PropPOSHarness.CreateValidatedPriceListDiscount`) rather than inserting orphan `Price List Line` rows.
- **Handle expected UI prompts explicitly:** When `Validate(...)` raises non-blocking informational warnings (`Message`) or user confirmations (`Confirm`) that real users click through (for example, overlapping Mix/Period discounts or price-tier warnings), declare the appropriate `[MessageHandler]` / `[ConfirmHandler]`. If a fuzzed setup fails `OnValidate` with an `Error`, treat it as a legitimately rejected configuration rather than forcing it into the database.

### 3. Dirty-data resilience tests: only UI-reachable incomplete cards
- Testing misconfigured master data (such as `87100.IncompleteItemSetupNeverCreatesUnpostablePOSEntry`) is valuable **only when a user can actually create and leave that state through standard BC Pages**.
- Examples of UI-reachable incomplete setups:
  - Creating/saving an Item Card with blank `Base Unit of Measure`, `Gen. Prod. Posting Group`, `VAT Prod. Posting Group`, or `Inventory Posting Group`, or picking a posting group that has no row in `General Posting Setup` / `VAT Posting Setup` / `Inventory Posting Setup`.
  - Leaving `Sales Account`, `Sales Line Disc. Account`, `COGS Account`, or `Sales VAT Account` blank on standard Posting Setup pages.
  - Attaching a Customer whose `Gen. Bus. Posting Group` has no matching `General Posting Setup` row for items already on the sale.
- Always construct these defects with `Validate(...)` + `Modify(true)` (never bypassing validation to fabricate states the UI forbids) and document which page allows the state.

---

## App Layout

- `src/Test Runners/`:
  - `PropTestRunnerOff.Codeunit.al` (`87001`): offline feature initializer with all `NPR Feature` and `NPR Feature Flag` rows set to `false`.
  - `PropTestRunnerOn.Codeunit.al` (`87002`): offline feature initializer with all rows set to `true`.
- `src/Libraries/`:
  - `PropRandomGenerators.Codeunit.al` (`87011`): isolated BigInteger LCG seeded from `al-runner --seed` (immune to `Library-*` `Randomize(1)` calls), boundary-biased generators, and action-trace recorder.
  - `PropPOSHarness.Codeunit.al` (`87012`): validated POS environment setup, price-list helper, random POS action dispatcher, and invariant oracles.
  - `PropPOSActionExec.Codeunit.al` (`87014`): transactional POS action executor (`Codeunit.Run()`).
  - `PropFeatureInitializer.Codeunit.al` (`87010`) and `PropPOSPageStack.Codeunit.al` (`87013`).
- `src/Tests/`:
  - `87100` `POSSaleToPostPropTests`: sale-to-ERP posting (`Item Ledger Entry` + balanced `G/L Entry`) and 14 UI-reachable incomplete item/customer/posting-setup defects.
  - `87101` `POSMixDiscPropTests`: Mix Discount `0% <= Discount % <= 100%` bounds across all 5 mix types, lots, and multi-level offers.
  - `87102` `POSQtyDiscPropTests`: Quantity Discount `0% <= Discount % <= 100%` bounds across overlapping multi-tier headers.
  - `87103` `POSPeriodDiscPropTests`: Period Discount `0% <= Discount % <= 100%` bounds across schedules and cross-VAT price conversions.
  - `87104` `POSStdDiscPropTests`: Standard BC `Sales Price List` discount `0% <= Discount % <= 100%` bounds.
  - `87105` `POSMoneyConservationPropTests`: active/completed sale money conservation and sale + exact return algebraic inverse.
  - `87106` `POSParkRestorePropTests`: park and restore round-trip preservation of lines, discounts, customer, totals, and postability.
  - `87107` `POSAllDiscCombinedPropTests`: all four discount engines enabled simultaneously with manual POS actions and ERP posting verification.

---

## Running and Debugging

`npm run test:property` defaults to `latest` from [`.github/bc-versions.yml`](../.github/bc-versions.yml) (currently BC29; override with `AL_RUNNER_BC_VERSION`). In CI (`.github/workflows/property-al-tests.yaml`), execution is currently gated to `workflow_dispatch` while the accompanying `Application/` fixes are tracked in a follow-up PR (`PrValidation.yaml` still compiles `property-tests/` on every PR). Run the full suite locally in both feature modes (`off` and `on` must both pass with zero failures and zero `not run` refusals once the fixes land):

```bash
NPR_FEATURE_MODE=off npm run test:property
NPR_FEATURE_MODE=on npm run test:property
```

Run a single codeunit or replay a failing seed with full AL call stack and recorded action trace:

```bash
# Run one suite (runner 87001 = off, 87002 = on)
al-runner test Application property-tests --bc-version 29 --test-data --test-runner 87001 --codeunit 87101

# Replay and explain a failing seed
al-runner test Application property-tests --bc-version 29 --test-data --test-runner 87001 --seed <seed> --explain Codeunit87101.MixDiscount_AllTypesAndRandomActions_DiscountPctAlwaysInRange
```

Check official AL compiler + CodeCops before opening a PR:

```bash
npm run al:compile -- --bc 27
```

---

## Contributor Checklist

Before adding a new property test suite:

1. Claim the next free object ID in `87100..87999` (`property-tests/app.json`).
2. Seed randomness once per `[Test]` via `_Rand.InitFromRunnerSeed()` and log every setup/action step with `_Rand.LogStep(...)` so failures print a complete reproducer trace.
3. Verify every mutated setup field is editable on its BC/NP Retail Page and uses `Validate(...)` + `Insert(true)` / `Modify(true)`.
4. Verify every mid-transaction mutation goes through real POS Action codeunits (or `TestPage`/page actions) inside a transactional `Codeunit.Run()` boundary.
5. Keep tests fast (~2-5 seconds per suite) so the full app stays well under the PR CI budget.
6. Verify across multiple fresh seeds in both `NPR_FEATURE_MODE=off` and `NPR_FEATURE_MODE=on`, and confirm `npm run al:compile -- --bc 27` reports `0` errors.
