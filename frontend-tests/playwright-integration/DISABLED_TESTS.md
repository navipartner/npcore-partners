# Disabled Playwright Tests on `al-runner`

This file tracks Playwright integration tests in `frontend-tests/playwright-integration/e2e/` that had to be disabled specifically because of `al-runner` "Not implemented" / refusal limitations.

## Newly Disabled for `al-runner`

**None (0 tests disabled).**

All previously active Playwright specs pass unmodified against `al-runner` (Microsoft CRONUS demo data + `PLAYWRIGHT.rapidstart`) in both `NPR_FEATURE_MODE=off` and `NPR_FEATURE_MODE=on`:

| Spec | Test | Status (`off` / `on`) |
| --- | --- | --- |
| `e2e/01 - hardwareConnector/hardware-connector.spec.ts` | `Prints last receipt` | PASS / PASS |
| `e2e/Editor/editorDesktop/sale.spec.ts` | `testing a sale of small draft beer` | PASS / PASS |
| `e2e/Editor/editorDesktop/desktop-editable-button.spec.ts` | `should create editable button with custom styling, icon, image, tooltip, conditional visibility, then copy and paste it` | PASS / PASS |
| `e2e/Editor/editorDesktop/desktop-editable-button-2.spec.ts` | `should add popup menu action to editable button` | PASS / PASS |
| `e2e/Editor/editorDesktop/desktop-editable-button-2.spec.ts` | `should add nested menu action to editable button` | PASS / PASS |
| `e2e/Editor/editorDesktop/desktop-editable-button-2.spec.ts` | `should add change view action to editable button` | PASS / PASS |

New core POS action coverage added in `e2e/pos-core-actions/pos-core-lifecycle.spec.ts` (`LOGIN` + `START_POS`, `ITEM`, `PAYMENT_2` Cash + `END_SALE`, `PAYMENT_2` Mock EFT + `END_SALE`, and `BALANCE_V4` End of Day) also passes in both `off` and `on` modes.

## Pre-existing Skipped Tests

42 tests across the remaining files in `e2e/` were already marked with `test.skip()` on `master` prior to the `al-runner` migration and remain untouched.
