import { Page } from '@playwright/test';
import { loginAndCreateLayout } from './loginAndCreateLayout';

export const login = async (
  page: Page,
  salePersonCode: string,
  uniqueLayoutKey: string,
  username?: string,
  password?: string
) => {
  await loginAndCreateLayout(page, uniqueLayoutKey, username, password);

  const frame = page.frameLocator('iframe');

  await frame
    .getByRole('contentinfo')
    .locator('svg[data-icon="gear"]')
    .click();
  await frame.getByRole('button', { name: 'Delete Layout' }).waitFor({ state: 'hidden' });

  await frame
    .getByText(salePersonCode, { exact: true })
    .click();
  await frame.getByText('OK', { exact: true }).click();

  const saleReady = frame
    .locator('#pos-editor-text-enter')
    .or(frame.getByRole('button', { name: 'Test Items' }))
    .or(frame.getByRole('button', { name: 'Go to Payment' }))
    .first();
  const agreeOnBalancingQty = frame.getByText('Do you agree?');
  const balancingText = frame.getByText('Confirm Bin Contents.');
  const unfinishedSaleText = page
    .locator('[class="spa-view spa-dialog no-animations shown"]')
    .getByText('There is an unfinished sale, do you want to resume it?');
  const paymentBinText = page.getByText('Payment bin has never been balanced');
  const unfinishedBalancingText = page.getByText(
    'Do you want to continue with balancing now?'
  );

  for (let attempt = 0; attempt < 10; attempt++) {
    const outcome = await Promise.race([
      saleReady.waitFor({ state: 'visible', timeout: 30000 }).then(() => 'sale' as const),
      agreeOnBalancingQty.waitFor({ state: 'visible', timeout: 30000 }).then(() => 'agree' as const),
      balancingText.waitFor({ state: 'visible', timeout: 30000 }).then(() => 'binConfirm' as const),
      unfinishedSaleText.waitFor({ state: 'visible', timeout: 30000 }).then(() => 'unfinishedSale' as const),
      paymentBinText.waitFor({ state: 'visible', timeout: 30000 }).then(() => 'paymentBin' as const),
      unfinishedBalancingText.waitFor({ state: 'visible', timeout: 30000 }).then(() => 'unfinishedBalancing' as const),
    ]);

    if (outcome === 'sale') {
      break;
    }

    if (outcome === 'agree') {
      const dialogYes = frame.locator('#button-dialog-yes div');
      const roleYes = frame.getByRole('button', { name: 'Yes', exact: true });
      if (await dialogYes.isVisible()) {
        await dialogYes.click();
      } else {
        await roleYes.click();
      }
      await agreeOnBalancingQty.waitFor({ state: 'hidden' });
    } else if (outcome === 'binConfirm') {
      await frame.locator('#button-dialog-yes div').click();
      await balancingText.waitFor({ state: 'hidden' });
    } else if (outcome === 'unfinishedSale') {
      await page.getByRole('button', { name: 'No' }).click();
      await unfinishedSaleText.waitFor({ state: 'hidden' });
    } else if (outcome === 'paymentBin') {
      await page.getByRole('button', { name: 'Yes' }).click();
      await paymentBinText.waitFor({ state: 'hidden' });
    } else if (outcome === 'unfinishedBalancing') {
      await page.getByRole('button', { name: 'Yes' }).click();
      const nothingToCount = page.locator(
        'text=There is nothing to count in this payment bin.'
      );
      const cancelBtn = frame.getByRole('button', { name: 'Cancel' });
      const nextStep = await Promise.race([
        nothingToCount.waitFor({ state: 'visible', timeout: 15000 }).then(() => 'ok' as const),
        cancelBtn.waitFor({ state: 'visible', timeout: 15000 }).then(() => 'cancel' as const),
      ]);
      if (nextStep === 'ok') {
        await page.getByRole('button', { name: 'OK' }).click();
      } else {
        await cancelBtn.click();
        await frame
          .locator('span')
          .filter({ hasText: 'Yes' })
          .first()
          .click();
      }
      await frame.getByText(salePersonCode, { exact: true }).click();
      await frame.getByText('OK', { exact: true }).click();
    }
  }

  await saleReady.waitFor({ state: 'visible', timeout: 30000 });
};
