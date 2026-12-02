import { expect, test, type FrameLocator, type Page } from "@playwright/test";

const BASE_URL = process.env.E2E_URL || "http://127.0.0.1:8787";

async function resetBridge(page: Page) {
  const res = await page.request.post(`${BASE_URL}/api/reset`);
  expect(res.ok()).toBeTruthy();
}

async function queryBackendState(page: Page, unitNo = "01") {
  const res = await page.request.post(`${BASE_URL}/api/query-state`, {
    data: { unitNo },
  });
  expect(res.ok()).toBeTruthy();
  return await res.json();
}

async function openDragonglassDirect(page: Page, user = "E2EWORKER1") {
  await page.request.post(`${BASE_URL}/api/set-user`, {
    data: { username: user },
  });
  await page.goto(`${BASE_URL}/dragonglass.html`);
  // Wait until Dragonglass finishes loading the layout and renders login or sale UI.
  await page.waitForFunction(
    () => {
      const txt = (document.body?.innerText || "").trim();
      return txt.length > 0 && !txt.includes("Loading POS, please wait");
    },
    null,
    { timeout: 60000 }
  );
}

async function loginOnDragonglass(root: Page | FrameLocator, pin = "1") {
  const pinDigit = root.getByText(pin, { exact: true }).first();
  if (await pinDigit.waitFor({ state: "visible", timeout: 10000 }).then(() => true).catch(() => false)) {
    await pinDigit.click();
    await root.getByText("OK", { exact: true }).first().click();
  }

  // Handle START_POS bin confirmation dialogs when opening a closed or unbalanced POS unit.
  const confirmBinYes = root.locator("#button-dialog-yes div");
  const agreeBtn = root.getByRole("button", { name: "Yes", exact: true });
  const saleReady = root.getByRole("button", { name: "Test Items" });

  for (let i = 0; i < 6; i++) {
    if (await saleReady.isVisible()) break;
    const appeared = await Promise.race([
      saleReady.waitFor({ state: "visible", timeout: 5000 }).then(() => "sale"),
      confirmBinYes.waitFor({ state: "visible", timeout: 5000 }).then(() => "dialogYes"),
      agreeBtn.waitFor({ state: "visible", timeout: 5000 }).then(() => "btnYes"),
    ]).catch(() => "none");

    if (appeared === "sale" || appeared === "none") break;
    if (appeared === "dialogYes") {
      await confirmBinYes.click({ timeout: 5000 }).catch(() => {});
      await confirmBinYes.waitFor({ state: "hidden", timeout: 10000 }).catch(() => {});
    } else if (appeared === "btnYes") {
      await agreeBtn.click({ timeout: 5000 }).catch(() => {});
      await agreeBtn.waitFor({ state: "hidden", timeout: 10000 }).catch(() => {});
    }
  }
  await saleReady.waitFor({ state: "visible", timeout: 20000 });
}

test.describe("Core POS actions lifecycle on al-runner (LOGIN, ITEM, PAYMENT_2 Cash & Mock EFT, BALANCE_V4)", () => {
  test.beforeEach(async ({ page }) => {
    await resetBridge(page);
  });

  test("LOGIN (+ START_POS from CLOSED unit), ITEM insert, and PAYMENT_2 Cash (+ embedded END_SALE)", async ({
    page,
  }) => {
    // Force POS Unit 01 to CLOSED before login so LOGIN genuinely triggers START_POS.
    const closeRes = await page.request.post(`${BASE_URL}/api/close-pos-unit`, {
      data: { unitNo: "01" },
    });
    expect(closeRes.ok()).toBeTruthy();
    const closedState = await queryBackendState(page, "01");
    expect(closedState.unitStatus).toBe("CLOSED");

    await openDragonglassDirect(page);
    await loginOnDragonglass(page, "1");

    const beforeState = await queryBackendState(page, "01");
    expect(beforeState.unitStatus).toBe("OPEN");
    const initialEntries = (beforeState.entries ?? []).length;

    // Insert Small Draft Beer via ITEM action button
    await page.getByRole("button", { name: "Test Items" }).click();
    await page.getByRole("button", { name: "Small Draft Beer" }).click();
    await expect(page.getByRole("cell", { name: "Small Draft Beer" })).toBeVisible({
      timeout: 15000,
    });

    const midState = await queryBackendState(page, "01");
    expect(
      (midState.saleLines ?? []).some((l: { description: string }) =>
        l.description.includes("Small Draft Beer")
      )
    ).toBe(true);

    // Pay with Cash via PAYMENT_2 -> PAYMENT_CASH -> END_SALE
    await page.getByRole("button", { name: "Go to Payment" }).click();
    const cashBtn = page.getByRole("button", { name: "Cash Payment" });
    await cashBtn.waitFor({ state: "visible", timeout: 15000 });
    await cashBtn.click();
    await page.locator("#button-dialog-ok div").click();

    await expect
      .poll(async () => ((await queryBackendState(page, "01")).entries ?? []).length, {
        timeout: 15000,
      })
      .toBeGreaterThan(initialEntries);
  });

  test("PAYMENT_2 with Mock EFT via real Hardware Connector WebSocket (+ embedded END_SALE)", async ({
    page,
  }) => {
    const cfgRes = await page.request.post(`${BASE_URL}/api/configure-eft-mock`, {
      data: { unitNo: "01", paymentType: "T" },
    });
    expect(cfgRes.ok()).toBeTruthy();

    await page.request.post(`${BASE_URL}/api/hwc-mode`, {
      data: { eftMode: "approve" },
    });
    await openDragonglassDirect(page);
    await loginOnDragonglass(page, "1");

    const initialEntries = ((await queryBackendState(page, "01")).entries ?? []).length;

    await page.getByRole("button", { name: "Test Items" }).click();
    await page.getByRole("button", { name: "Small Draft Beer" }).click();
    await expect(page.getByRole("cell", { name: "Small Draft Beer" })).toBeVisible({
      timeout: 15000,
    });

    await page.getByRole("button", { name: "Go to Payment" }).click();
    const terminalBtn = page.getByRole("button", { name: "Terminal", exact: true }).first();
    await terminalBtn.waitFor({ state: "visible", timeout: 15000 });
    await terminalBtn.click();

    const okBtn = page.locator("#button-dialog-ok div");
    if (await okBtn.waitFor({ state: "visible", timeout: 5000 }).then(() => true).catch(() => false)) {
      await okBtn.click();
    }

    await expect
      .poll(async () => {
        const s = await queryBackendState(page, "01");
        return {
          eftOk: (s.eftRequests ?? []).some((r: { successful: boolean }) => r.successful === true),
          entryPosted: (s.entries ?? []).length > initialEntries,
        };
      }, { timeout: 20000 })
      .toEqual({ eftOk: true, entryPosted: true });
  });

  test("BALANCE_V4 (End of Day X-Report) persists NPR POS Workshift Checkpoint", async ({
    page,
  }) => {
    await openDragonglassDirect(page);
    await loginOnDragonglass(page, "1");

    // Complete one cash sale so the shift has turnover before running BALANCE_V4
    await page.getByRole("button", { name: "Test Items" }).click();
    await page.getByRole("button", { name: "Small Draft Beer" }).click();
    await expect(page.getByRole("cell", { name: "Small Draft Beer" })).toBeVisible({
      timeout: 15000,
    });
    await page.getByRole("button", { name: "Go to Payment" }).click();
    const cashBtn = page.getByRole("button", { name: "Cash Payment" });
    await cashBtn.waitFor({ state: "visible", timeout: 15000 });
    await cashBtn.click();
    await page.locator("#button-dialog-ok div").click();
    await expect(page.getByRole("button", { name: "Other functions" })).toBeVisible({
      timeout: 15000,
    });

    const beforeCheckpoints = ((await queryBackendState(page, "01")).workshiftCheckpoints ?? []).length;

    await page.getByRole("button", { name: "Other functions" }).click();
    const xReportBtn = page.getByRole("button", { name: "POS Unit X-Report" });
    await xReportBtn.waitFor({ state: "visible", timeout: 15000 });
    await xReportBtn.click();

    await expect
      .poll(
        async () => ((await queryBackendState(page, "01")).workshiftCheckpoints ?? []).length,
        { timeout: 20000 }
      )
      .toBeGreaterThan(beforeCheckpoints);
  });
});
