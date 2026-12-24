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
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROMIUM,args:process.env.CNC_GPU_TEST==="metal"?["--enable-gpu","--use-angle=metal"]:[]});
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
    await page.goto('http://localhost/playground/?surface=canvas');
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
    page.setDefaultTimeout(4000);
    await page.goto('http://localhost/playground/');
    await page.waitForSelector('[data-cnc-live] small:text("WebAssembly")');
    const host=page.locator('.cnc-surface');
    const select=async label=>{
      await page.locator('[data-sample]').selectOption({label});
      await wait();
    };
    const button=name=>host.getByRole('button',{name,exact:true});
    await button('Save changes').click();
    await button('Saved').waitFor();
    const missing=[];
    for(let theme=0;theme<2;theme++){
      for(const sample of samples){
        await select(sample.name);
        const content=await host.evaluate(root=>[...root.children].some(el=>{
          if(el.inert || !el.clientWidth || !el.clientHeight) return false;
          if(el.tagName==='CANVAS'){
            const ctx=el.getContext('2d');
            return ctx && ctx.getImageData(0,0,el.width,el.height).data.some(v=>v);
          }
          return el.textContent.trim() || el.matches('input,textarea,progress,hr,button') ||
            (el.dataset.kind==='Container' && getComputedStyle(el).backgroundColor!=='rgba(0, 0, 0, 0)');
        }));
        if(!content) missing.push(sample.name);
      }
      await page.locator('[data-theme-toggle]').click();
    }
    assert.deepEqual(missing,[]);
    await select('Input');
    const field=host.getByRole('textbox');
    await field.fill('Kopi ☕');
    await wait();
    assert.equal(await field.inputValue(),'Kopi ☕');
    await select('Input OTP');
    await field.fill('1a2b345678');
    await wait();
    assert.equal(await field.inputValue(),'123456');
    await select('Slider');
    const range=host.getByRole('slider');
    const initial=await range.inputValue();
    await range.press('ArrowRight');
    await wait();
    assert.notEqual(await range.inputValue(),initial);
    await select('Dialog');
    await button('Open').click();
    await host.getByRole('dialog').waitFor();
    await page.keyboard.press('Escape');
    await host.getByRole('dialog').waitFor({state:'detached'});
    await button('Open').waitFor();
    assert.equal(await button('Open').evaluate(el=>el===document.activeElement),true);
    await select('Radio Group');
    await host.getByRole('radio',{name:'Team'}).check();
    await wait();
    assert(await host.getByRole('radio',{name:'Team'}).isChecked());
    await select('Context Menu');
    await button('Open').click({button:'right'});
    await button('Team').waitFor();
    await page.keyboard.press('Escape');
    await select('Virtual Data Grid');
    const rows=()=>host.evaluate(root=>[...root.children].map(el=>el.textContent+el.style.top).join('|'));
    const first=await rows();
    await host.hover();
    await page.mouse.wheel(0,160);
    await wait();
    assert.notEqual(await rows(),first);
    await select('Tabs');
    const tabs=host.getByRole('tab');
    await tabs.first().press('ArrowRight');
    await wait();
    assert.equal(await tabs.last().getAttribute('aria-selected'),'true');
    await select('Tab Bar');
    const oldTab=await tabs.first().elementHandle();
    await tabs.first().dragTo(tabs.last());
    await wait();
    assert.equal(await tabs.first().textContent(),'Team');
    assert(await tabs.last().evaluate((current,old)=>current===old,oldTab),'Lost keyed tab');
    await select('Resizable');
    const divider=host.getByRole('separator');
    const from=await divider.boundingBox();
    await page.mouse.move(from.x+4,from.y+10);
    await page.mouse.down();
    await page.mouse.move(from.x+60,from.y+10,{steps:5});
    await page.mouse.up();
    await wait();
    assert((await divider.boundingBox()).x>from.x+20);
    await select('Hover Card');
    await button('Team profile').focus();
    await host.getByText('Shared with your team').waitFor();
    await select('Input');
    await field.focus();
    await field.evaluate(el=>{
      el.dispatchEvent(new CompositionEvent('compositionstart'));
      el.value='珈琲';
      el.dispatchEvent(new InputEvent('input',{isComposing:true}));
      el.dispatchEvent(new CompositionEvent('compositionend',{data:el.value}));
      el.dispatchEvent(new InputEvent('input'));
      el.setSelectionRange(1,1);
    });
    await wait();
    assert.deepEqual(await field.evaluate(el=>[el.value,el.selectionStart]),['珈琲',1]);
    await page.locator('[data-disabled]').check();
    await wait();
    assert(await field.isDisabled());
    await select('Chart');
    await host.locator('canvas').waitFor();
    console.log('Hybrid gallery, both themes, UTF-8, OTP, slider, dialog, radio, menu, virtual scrolling and chart passed');
    if(process.env.CNC_GPU_TEST==='metal'){
      await page.goto('http://localhost/playground/?backend=webgpu');
      await page.waitForSelector('[data-cnc-live] small:text("WebAssembly")');
      await select('Chart');
      await host.locator('canvas[data-backend=webgpu]').waitFor();
      for(const label of ['Avatar','Code Block','Icons','Spinner','Chart']){
        await select(label);
        await host.locator('canvas[data-backend=webgpu]').first().waitFor();
        assert.equal(await host.locator('canvas[data-backend=canvas2d]').count(),0);
      }
      await host.screenshot({path:'build/gallery-metal.png'});
      console.log('Gallery Metal surfaces passed');
    }
    await page.goto('http://localhost/components/button/');
    await page.waitForSelector('[data-cnc-live] small:text("WebAssembly")',{timeout:5000});
    assert.deepEqual(errors,[]);
    console.log('Button, text focus, docs, and gallery passed',result);
  } finally { await browser.close(); }
})().catch(error=>{ console.error(error); process.exitCode=1; });
