const {chromium}=require('playwright-core');
const path=require('node:path');
const assert=require('node:assert/strict');
const dir=path.resolve(process.argv[2]||'build/web/counter');
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM,
    args:process.env.CNC_GPU_TEST==='metal'?['--enable-gpu','--use-angle=metal']:process.env.CNC_GPU_TEST?['--enable-unsafe-webgpu','--use-angle=swiftshader']:[]});
  try {
    const page=await browser.newPage({viewport:{width:480,height:520},deviceScaleFactor:2});
    page.setDefaultTimeout(3500);
    const errors=[];
    page.on('pageerror',e=>{console.error(e);errors.push(e);});
    page.on('console',m=>{if(m.type()==='error'||m.type()==='warning') console.log(m.text())});
    await page.route('**/*',route=>{
      const url=new URL(route.request().url());
      const file=path.resolve(dir,'.'+(url.pathname==='/'?'/index.html':url.pathname));
      if(url.host!=='localhost'||!file.startsWith(dir+path.sep)) return route.abort();
      return route.fulfill({path:file});
    });
    if (process.env.CNC_GPU_TEST) {
      await page.addInitScript(()=>{
        const request=GPUAdapter.prototype.requestDevice;
        GPUAdapter.prototype.requestDevice=async function(...args){
          window.adapterInfo=[this.info.vendor,this.info.architecture,this.info.isFallbackAdapter];
          window.testDevice=await request.apply(this,args);
          return window.testDevice;
        };
      });
    } else {
      await page.addInitScript(()=>Object.defineProperty(navigator,'gpu',{value:{requestAdapter:async()=>null}}));
    }
    await page.goto('http://localhost/?backend=webgpu');
    const button=name=>page.getByRole('button',{name,exact:true});
    const visible=text=>page.getByText(text,{exact:true}).waitFor();
    if (process.env.CNC_STARTER_TEST) {
      await page.setViewportSize({width:1120,height:740});
      await button('Notes').click();
      await visible('This view changes when the actor receives a navigation event.');
      if (process.env.CNC_ROUTER_TEST) {
        assert.equal(new URL(page.url()).hash,'#/notes');
        await page.goBack();
        await visible('Edit the app to add your first view.');
        await page.goForward();
        await visible('This view changes when the actor receives a navigation event.');
        await page.goto('http://localhost/?backend=webgpu#/notes/42?mode=edit');
        await page.reload();
        await visible('/notes/42?mode=edit');
        await page.goto('http://localhost/?backend=webgpu#/notes/not-an-id');
        await page.waitForURL(url=>url.hash==='#/notes/42?mode=edit');
        await page.goto('http://localhost/?backend=webgpu#/notes?filter=archived');
        await visible('Archived notes');
      } else assert.equal(new URL(page.url()).hash,'');
      await button('Overview').click();
      await visible('Edit the app to add your first view.');
      assert.deepEqual(errors,[]);
      console.log('Generated starter navigation passed');
      return;
    }
    await visible('Count: 0');
    assert.equal(await page.locator('canvas').count(),0);
    const field=page.getByRole('textbox',{name:'Counter label'});
    await field.fill('Kopi ☕');
    await visible('Kopi ☕: 0');
    await field.press('Tab');
    await page.keyboard.press('Enter');
    await visible('Kopi ☕: 1');
    await page.getByRole('checkbox').check();
    const canvas=page.locator('canvas');
    await canvas.waitFor();
    if(process.env.CNC_GPU_TEST) await page.waitForSelector('canvas[data-backend=webgpu]');
    if(process.env.CNC_GPU_TEST==='metal'){
      const adapter=await page.evaluate(()=>window.adapterInfo);
      console.log('Hardware adapter',adapter);
      assert.equal(adapter[2],false);
      assert.match(adapter[1],/metal/);
    }
    console.log('Canvas backend',await canvas.getAttribute('data-backend'));
    const editor=page.getByRole('textbox',{name:'Preview label'});
    await editor.fill('Coffee');
    await visible('Coffee: 1');
    assert.equal(await field.inputValue(),'Coffee');
    await page.setViewportSize({width:520,height:540});
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
    const box=await canvas.boundingBox();
    const overlay=await editor.boundingBox();
    assert.ok(overlay.y>box.y && overlay.y+overlay.height<=box.y+box.height);
    await page.screenshot({path:'build/platform-'+await canvas.getAttribute('data-backend')+'.png'});
    const frame=await canvas.screenshot();
    assert.ok(frame.length>2000,'Expected visible preview pixels');
    await canvas.click({position:{x:box.width/2,y:overlay.y-box.y-24}});
    await visible('Coffee: 2');
    const accessible=page.getByRole('button',{name:'Add one'});
    await accessible.focus();
    await accessible.press('Enter');
    await visible('Coffee: 3');
    if (process.env.CNC_GPU_TEST) {
      assert.equal(await canvas.getAttribute('data-backend'),'webgpu');
      await page.evaluate(()=>window.testDevice.destroy());
      await page.waitForSelector('canvas[data-backend=canvas2d]');
      await visible('Coffee: 3');
      console.log('Device loss preserved state');
    }
    await button('Reset').click();
    await visible('Count: 0');
    assert.equal(await field.inputValue(),'');
    assert.equal(await canvas.count(),0);
    await page.evaluate(async()=>{
      const {mount}=await import('./runtime.js');
      const second=document.createElement('main');
      document.body.append(second);
      window.unmount=await mount(second);
    });
    const second=page.locator('main').nth(1);
    await second.getByRole('button',{name:'Increment'}).click();
    await second.getByText('Count: 1',{exact:true}).waitFor();
    await page.locator('main').first().getByText('Count: 0',{exact:true}).waitFor();
    await page.evaluate(()=>window.unmount());
    assert.equal(await second.locator('*').count(),0);
    assert.deepEqual(errors,[]);
    console.log('Standalone DOM, keyboard, UTF-8, Canvas input and reset passed');
  } finally { await browser.close(); }
})().catch(e=>{ console.error(e); process.exitCode=1; });
