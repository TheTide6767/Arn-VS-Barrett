// Makes the computer play every fighter against every other one and prints the win rates.
// Needs Node and Playwright (npm install playwright && npx playwright install chromium).
// Usage: node tools/winrates.js [rounds]     more rounds = more accurate, default 10
const path = require('path');
const { chromium } = require('playwright');

(async () => {
  const rounds = +(process.argv[2] || 10);
  const browser = await chromium.launch();
  const page = await browser.newPage();
  await page.goto('file://' + path.resolve(__dirname, '../index.html'));
  await page.waitForTimeout(400);
  const result = await page.evaluate(rounds => {
    window.requestAnimationFrame = () => 0;                     // no drawing, just the fight logic
    startCut = startRound;                                      // skip intros and ultimate cutscenes
    ultCine = f => { ultT = 2; ultBy = f; };
    const wins = {}, played = {};
    for (const c of ROSTER) wins[c] = played[c] = 0;
    for (let k = 0; k < rounds; k++) for (const a of ROSTER) for (const b of ROSTER) {
      if (a === b) continue;
      diff = 1 + k % 2;                                         // half on Normal, half on Hard
      pick[0] = a; pick[1] = b; startMatch(true);
      F.forEach(f => f.ai = { timer: 9, intent: {}, blockT: 0 });
      for (let g = 0; mode !== 'matchover' && g < 40000; g++) { step(); if (mode === 'roundover') startRound(); }
      wins[F[0].won >= 2 ? a : b]++; played[a]++; played[b]++;
    }
    return ROSTER.map(c => [CH[c].name, wins[c], played[c]]);
  }, rounds);
  result.sort((x, y) => y[1] / y[2] - x[1] / x[2]);
  for (const [name, w, n] of result) console.log(`${name.padEnd(18)} ${(100 * w / n).toFixed(1)}%  (${w}/${n})`);
  await browser.close();
})();
