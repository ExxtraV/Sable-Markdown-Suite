// Draws the README graphics from graphics.html into docs/images/source/out as PNGs. Needs Playwright.
// On a Mac the lettering uses the system's own Charter. Run: node docs/images/source/render.js
const { chromium } = require('playwright');
const path = require('path');
const out = path.join(__dirname, 'out');

async function draw(browser, scale, names) {
  const page = await browser.newPage({ deviceScaleFactor: scale, viewport: { width: 1500, height: 900 } });
  await page.goto('file://' + path.join(__dirname, 'graphics.html'), { waitUntil: 'load' });
  for (const name of names) {
    await page.locator('#' + name).screenshot({ path: path.join(out, name + '.png'), omitBackground: true });
  }
}

(async () => {
  const browser = await chromium.launch();
  await draw(browser, 1.5, ['banner-dark', 'banner-light', 'focus', 'cards', 'themes', 'download-dark', 'download-light']);
  await draw(browser, 1, ['social-preview']);  // GitHub asks for exactly 1280 by 640
  await browser.close();
})();
