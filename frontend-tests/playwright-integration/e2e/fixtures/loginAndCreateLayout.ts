import { Page } from '@playwright/test';

export const loginAndCreateLayout = async (
  page: Page,
  uniqueLayoutKey: string,
  username?: string,
  password?: string
) => {
  await page.goto('/BC/Tablet.aspx?page=6150750&tenant=default');
  const shouldAuthenticate = await page
    .getByRole('button', { name: 'Sign In' })
    .count();
  if (shouldAuthenticate > 0) {
    await page.getByLabel('User name:').fill(username ?? '');
    await page.getByLabel('Password:').fill(password ?? '');
    await page.getByRole('button', { name: 'Sign In' }).click();
  }
  
  await page.waitForLoadState('networkidle');
  await page.waitForSelector('.spinner', { state: 'hidden', timeout: 240000 });

  const popupLocator = page.locator('[id=b3]');
  if ((await popupLocator.count()) > 0) {
    await page.getByRole('button', { name: 'OK' }).click();
  }
  const frame = page.frameLocator('iframe');
  await frame
    .getByRole('contentinfo')
    .locator('svg[data-icon="gear"]')
    .click();
  const newLayoutButton = frame.getByRole('button', { name: 'New Layout' });
  await newLayoutButton.waitFor({ state: 'visible' });
  await newLayoutButton.click();
  await frame
    .getByRole('button', { name: 'Copy Existing Layout' })
    .click();
  await frame
    .locator(
      '.new-layout-modal__content-inner > .select > .css-b62m3t-container > .react-select__control > .react-select__indicators'
    )
    .click();
  await frame
    .getByText('E2E Base layout', { exact: true })
    .click();

  const textboxIndex = (await frame
    .getByRole('textbox')
    .nth(3)
    .isVisible())
    ? 3
    : 2;

  await frame
    .getByRole('textbox')
    .nth(textboxIndex)
    .fill(`E2E Testing ${uniqueLayoutKey}`);

  await frame
    .getByRole('button', { name: 'Create', exact: true })
    .click();

  await frame.locator('.new-layout-modal').waitFor({ state: 'hidden' });
  await frame.getByRole('button', { name: 'Delete Layout' }).waitFor({ state: 'visible' });
};
