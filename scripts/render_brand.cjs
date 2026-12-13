// Render the project's original SVG mark to platform launcher assets.
const { chromium } = require('../.dart_tool/qa/node_modules/playwright');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
async function main() {
  const svg = fs.readFileSync(path.join(root,'assets/brand/mark.svg'),'utf8');
  const browser = await chromium.launch({channel:'chrome',headless:true});
  const page = await browser.newPage({deviceScaleFactor:1});
  const targets = [['web/favicon.png',32], ...[192,512].flatMap(n=>[
    [`web/icons/Icon-${n}.png`,n],[`web/icons/Icon-maskable-${n}.png`,n]
  ]), ...[['mdpi',48],['hdpi',72],['xhdpi',96],['xxhdpi',144],['xxxhdpi',192]].map(([density,n])=>[
    `android/app/src/main/res/mipmap-${density}/ic_launcher.png`,n
  ])];
  const iosPath='ios/Runner/Assets.xcassets/AppIcon.appiconset';
  const ios=JSON.parse(fs.readFileSync(path.join(root,iosPath,'Contents.json'),'utf8'));
  for(const icon of ios.images) {
    if(icon.filename) targets.push([`${iosPath}/${icon.filename}`,Math.round(parseFloat(icon.size)*parseFloat(icon.scale))]);
  }
  for(const [file,n] of targets) {
    await page.setViewportSize({width:n,height:n});
    await page.setContent(`<style>html,body{margin:0;width:100%;height:100%;overflow:hidden}svg{width:100%;height:100%}</style>${svg}`);
    await page.screenshot({path:path.join(root,file)});
  }
  await browser.close(); console.log(`Rendered ${targets.length} launcher assets from assets/brand/mark.svg.`);
}
main().catch(e=>{console.error(e);process.exitCode=1});
