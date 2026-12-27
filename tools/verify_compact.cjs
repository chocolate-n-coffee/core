// Exercise the checked-in WASM and the same DOM bridge used by Astro.
const {chromium}=require('playwright-core');
const assert=require('node:assert/strict');
const samples=require('../apps/web/src/gallery.json');
const path=require('node:path');

(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM});
  try {
    for (const deviceScaleFactor of [1,2]) {
      const page=await browser.newPage({deviceScaleFactor});
      page.setDefaultTimeout(4000);
      const errors=[];
      page.on('pageerror',err=>{errors.push(err); console.error(err);});
      await page.route('**/*',route=>{
        const file=new URL(route.request().url()).pathname.slice(1);
        if (!file) return route.fulfill({contentType:'text/html',body:`<link rel="stylesheet" href="/runtime.css">
          <style>@font-face{font-family:"CNC Atkinson";src:url(/cnc-font.ttf)}</style>
          <main style="width:380px;height:240px"></main>
          <script type="module">
          import {mount} from '/runtime.js';
          await mount(document.querySelector('main'),{ready(api,schedule){
            api.control(7,1);
            window.control=(action,value)=>{api.control(action,value);schedule()};
          }});
          </script>`});
        if(!['runtime.css','runtime.js','canvas.js','cnc.wasm','cnc-font.ttf'].includes(file)) return route.abort();
        return route.fulfill({path:path.resolve(file.startsWith('cnc')?'apps/web/public':'packages/platform/web',file)});
      });
      await page.goto('http://localhost/');
      await page.waitForFunction(()=>window.control);
      const draw=()=>page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r()))));
      const select=async name=>{
        await page.evaluate(i=>control(0,i),samples.findIndex(s=>s.name===name));
        await draw();
      };
      await select('Button');
      const picker=page.locator('[data-decorated]');
      const box=await picker.boundingBox();
      assert.equal(box.height,29);
      await picker.click();
      await draw();
      assert.equal(await picker.getAttribute('aria-label'),'Model selected');
      await page.evaluate(()=>control(4,1));
      await draw();
      assert.equal(await picker.getAttribute('aria-label'),'Choose model');
      assert.deepEqual(await picker.boundingBox(),box);
      assert.equal(await picker.textContent(),'');
      await select('Dropdown Menu');
      await page.getByRole('button',{name:'Open',exact:true}).click();
      await draw();
      assert.equal(await picker.getAttribute('aria-label'),'Personal');
      await picker.click();
      await draw();
      assert.equal(await picker.count(),0);
      await select('Icons');
      assert.equal(await page.locator('[data-decorated]').count(),2);
      await page.evaluate(()=>control(3,0));
      await draw();
      assert.equal(await page.locator('button:disabled').count(),2);
      await select('Typography');
      assert.deepEqual(await page.locator('span').evaluateAll(nodes=>nodes.map(n=>getComputedStyle(n).fontSize)),['15px','13px','12px','13px']);
      assert.equal(await page.locator('span').last().evaluate(n=>getComputedStyle(n).fontFamily),'monospace');
      await select('Textarea');
      const field=page.locator('main textarea');
      const edit=async value=>{
        await field.fill(value);
        await draw();
        return field.boundingBox();
      };
      const first=await edit('a');
      const last=await edit('中🙂\n'.repeat(6));
      assert(last.height>first.height*3);
      assert(Math.abs(first.y+first.height-last.y-last.height)<1);
      assert.equal((await edit('中🙂'.repeat(160))).height,last.height);
      assert.equal((await edit('W'.repeat(300))).height,last.height);
      await field.press('End');
      await draw();
      assert(await field.evaluate(n=>n.scrollTop>0));
      const mid=await edit('W'.repeat(40));
      await page.evaluate(()=>document.querySelector('main').style.width='200px');
      await draw();
      assert((await field.boundingBox()).height>mid.height);
      assert(await field.evaluate(n=>document.activeElement===n && n.selectionEnd===40));
      assert.equal((await edit('')).height,first.height);
      assert.deepEqual(errors,[]);
      await page.close();
      console.log('Compact controls passed at',deviceScaleFactor+'x');
    }
  } finally { await browser.close(); }
})().catch(e=>{console.error(e);process.exitCode=1});
