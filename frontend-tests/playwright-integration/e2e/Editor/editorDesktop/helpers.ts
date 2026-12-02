import { expect, FrameLocator, Page } from "@playwright/test";

export async function fillCaption(frame: FrameLocator, index: number, value: string) {
  const textbox = frame
    .locator("div")
    .filter({ hasText: /^Caption2nd Caption3rd Caption$/ })
    .getByRole("textbox")
    .nth(index);
  await textbox.click();
  await textbox.fill(value);
}

export async function openGearMenu(frame: FrameLocator) {
  await frame
    .getByRole("contentinfo")
    .locator('svg[data-icon="gear"]')
    .click();
  await frame.getByRole("button", { name: "Delete Layout" }).waitFor({ state: "visible" });
}

export async function clickEditableButton(frame: FrameLocator, childPosition: number) {
  await frame
    .locator(
      `div:nth-child(${childPosition}) > .editable-button__content > .editable-button__button`
    )
    .first()
    .click();
}

export async function saveAndOverwriteLayout(frame: FrameLocator, _page?: Page) {
  const saveButtons = frame.getByRole("button", { name: "Save" });
  // Wait for any button-editor modal Save button to unmount so only the edit-bar Save remains.
  await expect(saveButtons).toHaveCount(1);
  await saveButtons.click();
  const overwriteBtn = frame.getByRole("button", { name: "Overwrite current layout" });
  await overwriteBtn.waitFor({ state: "visible" });
  await overwriteBtn.click();
  await overwriteBtn.waitFor({ state: "hidden" });
  await frame.getByRole("button", { name: "Delete Layout" }).waitFor({ state: "hidden" });
}
