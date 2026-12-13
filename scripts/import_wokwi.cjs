// Read-only import from the public editor; never edits, saves, or starts it.
const { chromium } = require('../.dart_tool/qa/node_modules/playwright');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const project = 'https://wokwi.com/projects/483279631780060161';
const files = ['sketch.ino', 'diagram.json', 'bme280.chip.json', 'bme280.chip.c',
  'bh1750.chip.json', 'bh1750.chip.c', 'libraries.txt', 'soil.chip.json', 'soil.chip.c'];
async function main() {
  const browser = await chromium.connectOverCDP(process.env.CHROME_CDP || 'http://127.0.0.1:56173');
  try {
    const context = browser.contexts()[0];
    const page = context.pages().find(p => p.url() === project) || await context.newPage();
    if (page.url() !== project) await page.goto(project, {waitUntil: 'domcontentloaded'});
    await page.waitForFunction(() => typeof monaco !== 'undefined' && monaco.editor.getModels().length > 0);
    const output = path.resolve(__dirname, '../firmware/upstream');
    fs.mkdirSync(output, {recursive: true});
    const manifest = {project, importedAt: new Date().toISOString(), operation: 'read_only_tab_export', files: []};
    for (const name of files) {
      await page.getByText(name, {exact: true}).first().click();
      await page.waitForFunction(name => monaco.editor.getModels().some(m => m.uri.toString() === 'vfs:' + name), name);
      const source = await page.evaluate(name => monaco.editor.getModels().find(m => m.uri.toString() === 'vfs:' + name).getValue(), name);
      const target = path.join(output, name);
      if (fs.existsSync(target) && fs.readFileSync(target, 'utf8') !== source) {
        throw new Error('Existing upstream snapshot differs; refusing to overwrite ' + name);
      }
      fs.writeFileSync(target, source);
      manifest.files.push({name, bytes: Buffer.byteLength(source), sha256: crypto.createHash('sha256').update(source).digest('hex')});
    }
    fs.writeFileSync(path.join(output, 'import-manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
    console.log(JSON.stringify({operation: manifest.operation, files: manifest.files}, null, 2));
  } finally {await browser.close();}
}
main().catch(e => {console.error('Import stopped: ' + e.name); process.exitCode = 1;});
