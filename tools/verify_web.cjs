// Run after building apps/web. Serve only local dist files via Playwright.
const {chromium} = require('playwright-core');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const root = path.resolve('apps/web/dist');
const samples = require('../apps/web/src/gallery.json');
const views = fs.readFileSync('apps/workbench/examples.odin','utf8');
const names = [...views.matchAll(/^\s*\{"([^"]+)", "/gm)].map(match=>match[1]);
assert.deepEqual(samples.map(sample=>sample.name),names,'Gallery order must match the WASM view indices');
(async()=>{
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROMIUM});
  try {
    const page=await browser.newPage({viewport:{width:1230,height:850}});
    const errors=[];
    page.on('pageerror',error=>{errors.push(error); console.error(error);});
    page.on('console',msg=>{if(msg.type()==='error') console.error(msg.text());});
    await page.route('**/*',async route=>{
      const url=new URL(route.request().url());
      if(url.host!=='localhost') return route.abort();
      const file=path.resolve(root,'.'+decodeURIComponent(url.pathname)+(url.pathname.endsWith('/')?'index.html':''));
      if(!file.startsWith(root+path.sep) || !fs.existsSync(file)) return route.fulfill({status:404});
      return route.fulfill({path:file});
    });
    await page.goto('http://localhost/playground/');
    await page.waitForSelector('[data-cnc-live] small:text("WebAssembly")',{timeout:5000});
    const canvas=page.locator('[data-cnc-live] canvas');
    await page.evaluate(()=>document.fonts.ready);
    const wait=()=>page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r()))));
    await wait();
    const before=await canvas.screenshot({path:'build/playground.png'});
    const bounds=await canvas.boundingBox();
    await canvas.click({position:{x:bounds.width/2,y:bounds.height/2}});
    await page.mouse.move(0,0);
    await wait();
    const after=await canvas.screenshot({path:'build/playground-click.png'});
    assert(!before.equals(after),'Button failed to change');
    const result=await page.evaluate(async()=>{
      const selector=document.querySelector('[data-sample]');
      const canvas=document.querySelector('[data-cnc-live] canvas');
      const frame=()=>new Promise(r=>requestAnimationFrame(r));
      const draws=[];
      const root=canvas.closest('[data-cnc-live]');
      root.dataset.profile='';
      root.addEventListener('cnc-frame',e=>draws.push(e.detail));
      for(let mode=0;mode<2;mode++){
        for(let i=0;i<selector.options.length;i++){
          await frame();
          selector.selectedIndex=i;

          selector.dispatchEvent(new Event('change'));
          await frame();
          const pixels=canvas.getContext('2d').getImageData(0,0,canvas.width,canvas.height);
          const colors=new Set(new Uint32Array(pixels.data.buffer));
          if(colors.size<3) throw Error('Blank '+selector.options[i].text);

        }
        document.querySelector('[data-theme-toggle]').click();
      }
      draws.sort((a,b)=>a-b);
      const adapter=await navigator.gpu?.requestAdapter();
      return {count:selector.options.length*2,draws:draws.length,adapter:!!adapter,
        median:draws[Math.floor(draws.length*.5)],p95:draws[Math.floor(draws.length*.95)]};
    });
    assert.equal(result.count,2*samples.length);
    await page.locator('[data-sample]').selectOption({label:'Input'});
    await wait();
    await canvas.click();
    await wait();
    const blank=await canvas.screenshot();
    await page.keyboard.type('Odin');
    await wait();
    assert.equal(await page.evaluate(()=>document.activeElement.tagName),'TEXTAREA');
    const typed=await canvas.screenshot({path:'build/playground-input.png'});
    assert(!blank.equals(typed),'Input failed to redraw');
    await page.goto('http://localhost/components/button/');
    await page.waitForSelector('[data-cnc-live] small:text("WebAssembly")',{timeout:5000});
    assert.deepEqual(errors,[]);
    console.log('Button, text focus, docs, and gallery passed',result);
  } finally { await browser.close(); }
})().catch(error=>{ console.error(error); process.exitCode=1; });
