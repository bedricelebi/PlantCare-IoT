// Focused Chrome check: section latency, retained filters, requests, and frame pacing.
const {chromium}=require('../.dart_tool/qa/node_modules/playwright');
const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const base=process.env.APP_URL || 'https://plantcare-smart-garden.pages.dev';
const phase=process.env.NAV_PHASE || 'after';
const output=path.resolve('build/navigation',phase);
const routes=[['Overview','overview','A little care. A lot of growth.'],['Analytics','analytics','Growth, in perspective.'],['Automation','automation','Care, on your terms.'],['Activity','activity','Life around your plant.'],['Settings','settings','Your space, thoughtfully set.']];
const report={base,phase,sizes:[],errors:[],requests:{},joins:0};
async function main(){
  fs.mkdirSync(output,{recursive:true});
  const browser=await chromium.connectOverCDP('http://127.0.0.1:56173');
  try{
    const context=browser.contexts()[0];
    const page=context.pages().find(p=>p.url().startsWith(base)) || await context.newPage();
    await page.bringToFront();
    const devtools=await context.newCDPSession(page);
    await devtools.send('Network.enable');
    await devtools.send('Network.setCacheDisabled',{cacheDisabled:true});
    await devtools.send('Network.setBypassServiceWorker',{bypass:true});
    await page.goto(base+'/#/overview',{waitUntil:'networkidle'});
    await page.reload({waitUntil:'networkidle'});
    await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());
    if(await page.getByText('Sign in to your PlantCare workspace.',{exact:true}).count()){
      const source=context.pages().find(p=>p.url().startsWith('http://127.0.0.1:4174'));
      const key='sb-aejwolodpbdzzxczgydp-auth-token';
      const session=await source.evaluate(k=>localStorage.getItem(k),key);
      assert.ok(session);
      await page.evaluate(({key,session})=>localStorage.setItem(key,session),{key,session});
      await page.reload({waitUntil:'networkidle'});
      await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());
    }
    await page.getByText(routes[0][2],{exact:true}).waitFor();
    page.on('pageerror',e=>report.errors.push(e.message));
    page.on('response',r=>{if(r.url().includes('.supabase.co/rest/v1/')){const resource=new URL(r.url()).pathname.split('/').at(-1);report.requests[resource]=(report.requests[resource]||0)+1;assert.ok(r.status()<400,resource);}});
    page.on('websocket',ws=>ws.on('framesent',e=>{if(String(e.payload).includes('phx_join'))report.joins++;}));
    for(const [label,size] of [['desktop',{width:1440,height:1000}],['mobile',{width:390,height:844}]]){
      await page.setViewportSize(size);
      const nav=name=>page.getByRole(label==='desktop'?'button':'tab',{name,exact:true});
      const go=async r=>{await nav(r[0]).click();await page.getByText(r[2],{exact:true}).waitFor();};
      await go(routes[1]);
      await page.getByRole('checkbox',{name:'Temperature',exact:true}).click();
      await go(routes[3]);
      await page.getByRole('checkbox',{name:'Needs attention',exact:true}).click();
      await go(routes[1]);
      const selected=async name=>page.getByRole('checkbox',{name,exact:true}).evaluate(el=>el.getAttribute('aria-checked')==='true'||el.getAttribute('aria-pressed')==='true'||el.getAttribute('aria-selected')==='true'||el.hasAttribute('checked'));
      const metricRetained=await selected('Temperature');
      await go(routes[3]);
      const filterRetained=await selected('Needs attention');
      if(phase!=='before'){assert.ok(metricRetained,'Analytics metric retained');assert.ok(filterRetained,'Activity filter retained');}
      // Warm each section once; measure revisits independently of lazy first builds.
      for(const r of routes){
        await go(r);
        if(phase!=='before'){
          await page.waitForTimeout(200);
          await page.screenshot({path:path.join(output,label+'-'+r[1]+'.png')});
        }
      }
      await page.evaluate(()=>{
        window.navPerf={frames:[],tasks:[],last:0};
        window.navObserver=new PerformanceObserver(list=>window.navPerf.tasks.push(...list.getEntries().map(e=>e.duration)));
        window.navObserver.observe({type:'longtask',buffered:false});
        const tick=t=>{if(!window.navPerf)return;if(window.navPerf.last)window.navPerf.frames.push(t-window.navPerf.last);window.navPerf.last=t;window.navFrame=requestAnimationFrame(tick);};
        window.navFrame=requestAnimationFrame(tick);
      });
      const latencies=[];
      for(let cycle=0;cycle<2;cycle++)for(const r of routes){
        await nav(r[0]).evaluate(el=>el.addEventListener('pointerdown',()=>window.navClickStart=performance.now(),{once:true}));
        await go(r);
        latencies.push(await page.evaluate(()=>performance.now()-window.navClickStart));
        await page.waitForTimeout(220);
      }
      const timing=await page.evaluate(()=>{cancelAnimationFrame(window.navFrame);window.navObserver.disconnect();const p=window.navPerf;window.navPerf=null;return p;});
      const sorted=latencies.slice().sort((a,b)=>a-b),frames=timing.frames.slice().sort((a,b)=>a-b);
      const result={label,metricRetained,filterRetained,switches:latencies.length,latenciesMs:latencies.map(v=>+v.toFixed(1)),medianMs:+sorted[Math.floor(sorted.length/2)].toFixed(1),p95Ms:+sorted[Math.floor(sorted.length*.95)].toFixed(1),frameMedianMs:+frames[Math.floor(frames.length/2)].toFixed(1),frameP95Ms:+frames[Math.floor(frames.length*.95)].toFixed(1),longFrames:frames.filter(v=>v>34).length,totalFrames:frames.length,longTasks:timing.tasks};
      await go(routes[0]);
      await page.waitForTimeout(250);
      await page.screenshot({path:path.join(output,label+'-overview.png')});
      report.sizes.push(result);
    }
    assert.deepEqual(report.errors,[]);
    report.passed=true;
  }finally{fs.writeFileSync(path.join(output,'report.json'),JSON.stringify(report,null,2));await browser.close();}
  console.log(JSON.stringify(report));
}
main().then(()=>process.exit(0)).catch(e=>{console.error(e.message);process.exit(1)});
