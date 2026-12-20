const { chromium } = require('playwright');
(async () => {
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const page = await browser.newPage({ viewport: { width: 1200, height: 700 }, deviceScaleFactor: 2 });
  page.on('console', m => console.log('console:', m.text()));
  page.on('pageerror', e => console.log('error:', e.message));
  await page.goto('http://127.0.0.1:8765/index.html');
  await page.waitForFunction('window.done === true', null, { timeout: 30000 });
  await page.screenshot({ path: process.argv[2] });
  await browser.close();
})();
