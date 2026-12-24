const {chromium}=require('playwright-core');
const assert=require('node:assert/strict');
const path=require('node:path');
const root=path.resolve(process.argv[2]||'apps/web/dist');
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM});
  try {
    const page=await browser.newPage({viewport:{width:1050,height:850}});
    const errors=[];
    page.setDefaultTimeout(5000);
    page.on('response',r=>{if(r.status()>=400) errors.push([r.status(),r.url()]);});
    page.on('pageerror',e=>{console.error(e);errors.push(e);});
    page.on('console',m=>{if(m.type()==='error') console.error(m.text());});
    if (!process.env.CNC_ASTRO_DEV) await page.route('**/*',r=>{
      const u=new URL(r.request().url());
      const file=path.resolve(root,'.'+u.pathname+(u.pathname.endsWith('/')?'index.html':''));
      return u.hostname==='localhost' && file.startsWith(root+path.sep)?r.fulfill({path:file}):r.abort();
    });
    if(process.argv[2]){
      await page.goto('http://localhost/');
      await page.waitForFunction(()=>document.querySelectorAll('cnc-astro-host[data-ready]').length===3);
      assert(await page.getByRole('button',{name:'Publish',exact:true}).isDisabled());
      await page.getByText('February 2024').waitFor();
      await page.getByRole('button',{name:'Increment'}).click();
      await page.getByText('Count: 1').waitFor();
      assert.deepEqual(errors,[]);
      console.log('Packed Button, Calendar and standalone CncApp passed');
      return;
    }
    await page.goto((process.env.CNC_ASTRO_DEV||'http://localhost')+'/astro/');
    await page.locator('#day[data-ready]').waitFor();
    const day=name=>page.locator('#day').getByRole('button',{name,exact:true});
    const confirm=page.locator('#confirm .cnc-surface button');
    await confirm.waitFor();
    await page.screenshot({path:'build/astro-widgets.png'});
    await day('25').click();
    await page.getByText('2026-12-25',{exact:true}).waitFor();
    await confirm.press('Enter');
    await page.getByText('Confirmed for 2026-12-25').waitFor();
    await day('›').click();
    await page.getByText('January 2027').waitFor();
    await page.setViewportSize({width:375,height:740});
    await day('1').click();
    await page.getByText('2027-01-01',{exact:true}).waitFor();
    assert.equal(await page.locator('canvas').count(),0);
    assert.deepEqual(errors,[]);
    console.log('Astro Button, Calendar, events and mobile layout passed');
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
