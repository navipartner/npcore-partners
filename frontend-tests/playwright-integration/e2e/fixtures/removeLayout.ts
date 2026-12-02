import { expect, Page } from "@playwright/test";

export const removeLayout = async (page: Page, uniqueKey: string) => {
  const frame = page.frameLocator("iframe");
  const gearIcon = frame.getByRole("contentinfo").locator('svg[data-icon="gear"]');
  const deleteLayoutBtn = frame.getByRole("button", { name: "Delete Layout" });
  const layoutDropdownIndicator = frame.locator(".react-select__indicator").first();
  const selectedLayoutValue = frame.locator(".react-select__single-value").first();

  const missingDialog = page.getByText("does not exist anymore.");
  if (await missingDialog.isVisible()) {
    await page.getByRole("button", { name: "OK" }).click();
    await missingDialog.waitFor({ state: "hidden" });
  }

  if (await deleteLayoutBtn.isHidden()) {
    await gearIcon.click();
  }
  await deleteLayoutBtn.waitFor({ state: "visible" });

  // Dragonglass assigns the newly selected layout after a 1s debounce once edit mode closes
  // (AssignPOSLayout -> GetAssignedPOSLayout), only when assigned layoutId differs from Shop 1 ENU.
  const isLocalBridge = /127\.0\.0\.1|localhost/.test(page.url());
  const waitForBaseAssignment = () =>
    isLocalBridge
      ? page
          .waitForResponse(
            (res) =>
              res.url().includes("/api/invoke") &&
              (res.request().postData() ?? "").includes("GetAssignedPOSLayout"),
            { timeout: 2500 }
          )
          .catch(() => null)
      : Promise.resolve(null);

  const cannotDeleteDialog = frame.getByText(
    "You cannot delete the layout currently assigned to this POS unit"
  );
  const confirmYes = frame.locator("span").filter({ hasText: "Yes" }).first();

  for (let attempt = 0; attempt < 3; attempt++) {
    const assignedLayoutDone = waitForBaseAssignment();

    await layoutDropdownIndicator.click();
    const baseLayoutOption = frame.getByText("SHOP 1 ENU [Classic1]");
    await baseLayoutOption.first().waitFor({ state: "visible" });
    if (await baseLayoutOption.nth(1).isVisible()) {
      await baseLayoutOption.nth(1).click();
    } else {
      await baseLayoutOption.first().click();
    }
    await expect(selectedLayoutValue).toContainText(/shop 1 enu/i);

    // Exit edit mode so Dragonglass's debounced AssignPOSLayout runs if needed.
    await gearIcon.click();
    await deleteLayoutBtn.waitFor({ state: "hidden" });
    await assignedLayoutDone;

    // Re-enter edit mode and select the test layout for deletion.
    await gearIcon.click();
    await deleteLayoutBtn.waitFor({ state: "visible" });
    await expect(selectedLayoutValue).toContainText(/shop 1 enu/i);

    await layoutDropdownIndicator.click({ timeout: 10000 });
    const targetOption = frame.getByText(uniqueKey);
    await targetOption.waitFor({ state: "visible" });
    await targetOption.click();
    await expect(selectedLayoutValue).toContainText(uniqueKey);
    await deleteLayoutBtn.click();

    const result = await Promise.race([
      confirmYes.waitFor({ state: "visible", timeout: 15000 }).then(() => "confirm" as const),
      cannotDeleteDialog.waitFor({ state: "visible", timeout: 15000 }).then(() => "assigned" as const),
    ]);

    if (result === "confirm") {
      await confirmYes.click();
      await confirmYes.waitFor({ state: "hidden" });
      return;
    }

    // On a slower backend where the 1s debounce had not completed yet, dismiss and retry.
    await frame.getByText("OK", { exact: true }).first().click();
    await cannotDeleteDialog.waitFor({ state: "hidden" });
  }

  throw new Error(`Failed to delete layout "${uniqueKey}": still assigned to POS unit.`);
};
