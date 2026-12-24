// Local hardware check. Report browser frame intervals, not GPU execution time.
const {chromium}=require('playwright-core');
const path=require('node:path');
const assert=require('node:assert/strict');
const root=path.resolve('build/web/counter');
(async()=>{
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM,
    args:['--enable-gpu','--use-angle=metal']});
  try {
    const captures=[];
    console.log('Chromium',browser.version());
    for (const backend of ['canvas2d','webgpu']) {
      const page=await browser.newPage({viewport:{width:640,height:540},deviceScaleFactor:2});
      page.setDefaultTimeout(8000);
      await page.route('**/*',r=>{
        const u=new URL(r.request().url());
        const file=path.resolve(root,'.'+(u.pathname==='/'?'/index.html':u.pathname));
        return u.host==='localhost' && file.startsWith(root+path.sep)?r.fulfill({path:file}):r.abort();
      });
      await page.goto('http://localhost/?backend='+backend);
      await page.getByRole('checkbox').check();
      await page.waitForSelector('canvas[data-backend='+backend+']');
      await page.mouse.move(0,0);
      captures.push((await page.screenshot()).toString('base64'));
      const report=await page.evaluate(async()=>{
        const adapter=await navigator.gpu.requestAdapter();
        const frame=()=>new Promise(resolve=>requestAnimationFrame(resolve));
        const el=document.querySelector('button');
        const samples=[],latency=[];
        let prev=await frame();
        for(let i=0;i<132;i++){
          const start=performance.now();
          el.click();
          const time=await frame();
          if(i>=12) {samples.push(time-prev);latency.push(performance.now()-start);}
          prev=time;
          if(document.querySelector('span').textContent!=='Count: '+(i+1)) throw Error('Lost action');
        }
        const stats=list=>{
          list.sort((a,b)=>a-b);
          return [list[60],list[114]].map(n=>Math.round(n*100)/100);
        };
        return {vendor:adapter.info.vendor,arch:adapter.info.architecture,fallback:adapter.info.isFallbackAdapter,
          intervalMs:stats(samples),clickToDomMs:stats(latency),slowFrames:samples.filter(n=>n>25).length};
      });
      assert.equal(report.fallback,false);
      console.log(backend,report);
      if (captures.length===2) {
        const error=await page.evaluate(async data=>{
          const pixels=await Promise.all(data.map(async base64=>{
            const img=new Image();
            img.src='data:image/png;base64,'+base64;
            await img.decode();
            const c=new OffscreenCanvas(img.width,img.height).getContext('2d');
            c.drawImage(img,0,0);
            const b=document.querySelector('canvas').getBoundingClientRect();
            return c.getImageData(b.x*2,b.y*2,b.width*2,b.height*2).data;
          }));
          return pixels[0].reduce((sum,v,i)=>sum+Math.abs(v-pixels[1][i]),0)/pixels[0].length;
        },captures);
        console.log('Canvas mean absolute channel difference',error);
        assert(error<3,'Unexpected renderer divergence');
      }
      await page.close();
    }
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
