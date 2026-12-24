// Values follow core.Key. Browser-specific events stay on this side of the ABI.
const keys = ['', 'Tab','Enter',' ','Escape','ArrowLeft','ArrowRight','Home','End',
  'PageUp','PageDown','1','2','3','ArrowUp','ArrowDown','Backspace','Delete','a','c','v','x','z'];
const variants = new Set(['Button','Alert','Aspect Ratio','Bubble','Chart','Checkbox','Collapsible',
  'Direction','Field','Label','Message','Message Scroller','Progress','Sheet','Switch','Toggle','Trace']);
const rgba = v => `rgba(${v&255},${v>>>8&255},${v>>>16&255},${(v>>>24)/255})`;
const decoder = new TextDecoder(), encoder = new TextEncoder();
let modulePromise;

function renderer(ctx, read) {
  return {
    box(x,y,w,h,r,stroke,color) {
      if (w<=0 || h<=0) return;
      ctx.beginPath();
      ctx.roundRect(x,y,w,h,Math.max(0,r));
      if (stroke) {
        ctx.lineWidth=stroke;
        ctx.strokeStyle=rgba(color);
        ctx.stroke();
      } else {
        ctx.fillStyle=rgba(color);
        ctx.fill();
      }
    },
    clip(x,y,w,h) {
      ctx.restore();
      ctx.save();
      if (w<0) return;
      ctx.beginPath();
      ctx.rect(x,y,w,h);
      ctx.clip();
    },
    label(ptr,n,x,y,size,width,height,color,wrap,paint) {
      const text=read(ptr,n);
      ctx.font=`${size}px "CNC Atkinson", sans-serif`;
      const measure=s=>ctx.measureText(s).width;
      if (!wrap && !paint) return measure(text.split('\n',1)[0]);
      const lines=[];
      for (const paragraph of text.split('\n')) {
        let line='';
        if (!wrap) {
          line=paragraph;
          if (measure(line)>width) {
            const chars=Array.from(line);
            let low=0,high=chars.length;
            while(low<high) {
              const mid=Math.ceil((low+high)/2);
              if (measure(chars.slice(0,mid).join('')+'…')<=width) low=mid;
              else high=mid-1;
            }
            line=chars.slice(0,low).join('')+'…';
          }
          lines.push(line);
          break;
        }
        for (const word of paragraph.split(' ')) {
          const next=line?line+' '+word:word;
          if (line && measure(next)>width) { lines.push(line); line=word; }
          else line=next;
        }
        lines.push(line);
      }
      const step=size*1.3;
      if (paint && width>0 && height>0) {
        ctx.save();
        ctx.beginPath(); ctx.rect(x,y,width,height); ctx.clip();
        ctx.fillStyle=rgba(color);
        lines.forEach((line,i)=>ctx.fillText(line,x,y+size+i*step));
        ctx.restore();
      }
      return lines.length*step;
    }
  };
}

export async function mount(root, samples) {
  const get=s=>root.querySelector(s);
  const canvas=get('canvas'), ctx=canvas.getContext('2d');
  const field=get('textarea'), picker=get('[type=file]'), menu=get('[data-native]');
  const selector=get('[data-sample]'), variant=get('[data-state] select');
  const disabled=get('[data-disabled]'), toggle=get('[data-theme-toggle]'), height=get('[type=range]');
  let api,editing=false,dark=false,pending=0,active=Number(root.dataset.index);
  const bytes=(p,n)=>new Uint8Array(api.memory.buffer,p,n);
  const read=(p,n)=>decoder.decode(bytes(p,n));
  const write=s=>encoder.encodeInto(s,bytes(api.input_buffer(),8192)).written;
  const bridge={
    ...renderer(ctx,read),
    edit(enabled) {
      editing=!!enabled;
      if (editing && document.activeElement===canvas) field.focus({preventScroll:true});
      if (!editing && document.activeElement===field) canvas.focus({preventScroll:true});
    },
    caret(x,y) { field.style.left=x+'px'; field.style.top=y+'px'; },
    effect(command) {
      if (command===1) { picker.value=''; picker.click(); }
      if (command>=10) {
        menu.hidden=false; menu.selectedIndex=command-10; menu.focus();
        if (menu.showPicker && navigator.userActivation.isActive) menu.showPicker();
      }
    }
  };
  modulePromise ??= fetch('/cnc.wasm').then(async response=>{
    if (!response.ok) throw Error('Cannot load CNC');
    return WebAssembly.compile(await response.arrayBuffer());
  });
  const module=await modulePromise;
  const instance=await WebAssembly.instantiate(module,{
    cnc:bridge,
    odin_env:{ sin:Math.sin, cos:Math.cos, tick_now:()=>performance.now(),
      rand_bytes:(p,n)=>crypto.getRandomValues(bytes(p,n)),
      write:(fd,p,n)=>{ console[fd===2?'error':'log'](read(p,n)); return n; } }
  });
  api=instance.exports;
  api._start();
  if (api.sample_count()!==samples.length) throw Error('Rebuild cnc.wasm to match the catalog');
  function paint() {
    pending=0;
    const w=canvas.clientWidth,h=canvas.clientHeight,scale=Math.min(window.devicePixelRatio||1,3);
    if (!w || !h || !canvas.isConnected) return;
    if (canvas.width!==Math.round(w*scale) || canvas.height!==Math.round(h*scale)) {
      canvas.width=Math.round(w*scale); canvas.height=Math.round(h*scale);
    }
    ctx.setTransform(scale,0,0,scale,0,0);
    ctx.fillStyle=dark?'#14171d':'#f4f6fa';
    ctx.fillRect(0,0,w,h);
    ctx.save();
    const start=performance.now();
    const animate=api.draw(w,h,scale,Math.floor(start));
    if (root.hasAttribute('data-profile')) {
      root.dispatchEvent(new CustomEvent('cnc-frame',{detail:performance.now()-start}));
    }
    ctx.restore();
    if (animate) schedule();
  }
  function schedule() { if (!pending) pending=requestAnimationFrame(paint); }
  function control(action,index=0) { api.control(action,index); schedule(); }
  function reset() {
    variant.selectedIndex=0; disabled.checked=false; menu.hidden=true;
    control(2);
  }
  function choose(index) {
    active=index;
    const sample=samples[active];
    const h=Math.max(240,sample.height+48);
    canvas.style.height=h+'px';
    canvas.setAttribute('aria-label',sample.name+' interactive example');
    get('[data-state]').hidden=!variants.has(sample.name);
    if (height) {
      height.value=String(h);
      get('[data-help]').textContent=sample.help;
      get('code').textContent=sample.code;
    }
    control(0,active);
    reset();
  }
  picker.onchange=()=>{ if(picker.files.length) control(6,write(picker.files[0].name)); };
  menu.onchange=()=>{ control(5,menu.selectedIndex); menu.hidden=true; };
  menu.onblur=()=>{ menu.hidden=true; };
  if (selector) selector.onchange=()=>choose(Number(selector.value));
  if (height) height.oninput=()=>{ canvas.style.height=height.value+'px'; schedule(); };
  toggle.onclick=()=>{
    dark=!dark;
    toggle.textContent=dark?'Light theme':'Dark theme';
    control(1);
  };
  disabled.onchange=()=>control(3);
  variant.onchange=()=>control(4,variant.selectedIndex);
  get('[data-reset]').onclick=reset;
  function send(kind,e={},text='') {
    const rect=canvas.getBoundingClientRect();
    const key=e.key?.length===1?e.key.toLowerCase():e.key;
    const mods=Number(!!e.shiftKey)+2*Number(!!(e.metaKey||e.ctrlKey))+4*(e.buttons&1)+8*Number(e.button===2);
    const changed=api.dispatch(kind,(e.clientX??rect.left)-rect.left,(e.clientY??rect.top)-rect.top,
      e.deltaY||0,Math.max(0,keys.indexOf(key)),mods,write(text));
    if(changed) schedule();
    return changed;
  }
  canvas.onpointerdown=e=>{
    e.preventDefault();
    (editing?field:canvas).focus({preventScroll:true});
    canvas.setPointerCapture(e.pointerId);
    send(1,e);
  };
  canvas.onpointermove=e=>send(0,e);
  canvas.onpointerup=e=>send(2,e);
  canvas.onpointerleave=e=>send(4,e);
  canvas.onpointercancel=e=>send(11,e);
  canvas.oncontextmenu=e=>e.preventDefault();
  canvas.addEventListener('wheel',e=>{if(send(5,e)) e.preventDefault();},{passive:false});
  for(const target of [field,canvas]) {
    target.onkeydown=e=>{
      if(e.isComposing) return;
      if(e.key==='Tab') {
        if(e.shiftKey || root.dataset.tabbed==='1') { delete root.dataset.tabbed; return; }
        root.dataset.tabbed='1';
        if(send(6,e)) e.preventDefault();
        return;
      }
      if((e.metaKey||e.ctrlKey) && ['v','x','c'].includes(e.key)) return;
      if(send(6,e)) e.preventDefault();
    };
    target.onblur=e=>{ if(e.relatedTarget!==field && e.relatedTarget!==canvas) { delete root.dataset.tabbed; send(11); } };
  }
  field.oncompositionupdate=e=>send(9,e,e.data);
  field.oncompositionend=e=>{ send(9,e,''); send(8,e,e.data); field.value=''; };
  field.oninput=e=>{
    if(e.isComposing || e.inputType==='insertCompositionText') return;
    if(field.value) send(8,e,field.value);
    field.value='';
  };
  choose(active);
  if (document.documentElement.dataset.theme==='dark') toggle.click();
  get('small').textContent='Odin · WebAssembly';
  new ResizeObserver(schedule).observe(canvas);
  if (!document.fonts.check('16px "CNC Atkinson"') || ![...document.fonts].some(f=>f.family==='CNC Atkinson')) {
    const font=new FontFace('CNC Atkinson','url(/cnc-font.ttf)');
    document.fonts.add(await font.load());
    schedule();
  }
}
