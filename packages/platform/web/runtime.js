import {renderer,rgba,fontFamily,fontWeight} from './canvas.js';

// Keep IDs as BigInts across the ABI. Odin hashes use more than 53 bits.
const kinds = ['Empty','Container','Scaffold','Text','Button','Tab','Badge','Separator',
  'Progress','Checkbox','Switch','Radio','Slider','Text_Field','Overlay','Virtual_List','Divider','Card','Menu_Item'];
const tags = {Slider:"input",Text:'span', Button:'button', Tab:'button', Checkbox:'label', Switch:'label',
  Radio:'label', Text_Field:'input', Progress:'progress', Badge:'span', Separator:'hr', Menu_Item:'button'};
const px = value => value+'px';
const assets = file => new URL(file,import.meta.url);

export async function mount(root,{backend='canvas2d',wasm=assets('cnc.wasm'),effect=()=>{},ready=()=>{},frame=()=>{}}={}) {
  const decoder=new TextDecoder(), encoder=new TextEncoder();
  const elements=new Map(), layers=new Map(), seen=new Set();
  const measure=renderer(new OffscreenCanvas(1,1).getContext('2d'),read);
  let api, current, pending=0, disposed=false, graphics, requested=false, order, scale;
  root.classList.add('cnc-surface');
  const abort=new AbortController();
  let focused,modal,previousModal,popup,drag,scrollTouch,painting=false;
  const motion=matchMedia('(prefers-reduced-motion: reduce)');
  const scheme=matchMedia('(prefers-color-scheme: dark)');
  const listeners={signal:abort.signal};
  const groupPrefix='cnc-'+Array.from(crypto.getRandomValues(new Uint32Array(3))).join('-');
  let contiguous=null;
  const tabGroups=new Map(), masks=new Map();
  function send(kind,e,key=0,dy=0) {
    if (painting || !api) return false;
    const r=root.getBoundingClientRect();
    const changed=api.dispatch(kind,(e.clientX??r.left)-r.left,(e.clientY??r.top)-r.top,
      dy,key,Number(e.shiftKey??false)|(e.buttons&1?4:0)|(e.button===2?8:0),0);
    if (changed) schedule();
    return changed;
  }
  function bytes(p,n) { return new Uint8Array(api.memory.buffer,p,n); }
  function read(p,n) { return decoder.decode(bytes(p,n)); }
  function schedule() {
    if (!pending && !disposed) pending=requestAnimationFrame(paint);
  }
  function action(id,text) {
    const data=text===undefined?null:encoder.encode(text);
    if (data && data.length>8192) { schedule(); return; }
    if (data) bytes(api.input_buffer(),data.length).set(data);
    api.action(id,data?.length??-1,0);
    schedule();
  }
  function create(tag,id,kind) {
    const el=document.createElement(tag);
    if (tag==='button') el.onclick=()=>action(id);
    if (tag==='label') {
      const check=document.createElement('input');
      check.type=kind==='Radio'?'radio':'checkbox';
      if (kind==='Switch') check.setAttribute('role','switch');
      check.onchange=()=>action(id);
      el.append(check,document.createTextNode(''));
    }
    if (kind==='Slider' && tag==='input') {
      el.type='range'; el.min='0'; el.max='1';
      el.oninput=()=>{api.action(id,-2,el.valueAsNumber);schedule();};
    } else if (tag==='input'||tag==='textarea') {
      el.oncompositionstart=()=>{el.composing=true;};
      el.oncompositionend=()=>{el.composing=false;action(id,el.value);el.committed=el.value;};
      el.oninput=e=>{
        if (!e.isComposing && !el.composing && el.committed!==el.value) action(id,el.value);
        el.committed=undefined;
      };
    }
    if (tag==='canvas') {
      el.setAttribute('role','img');
      el.onpointerdown=e=>{el.setPointerCapture(e.pointerId);send(1,e);};
      el.onpointermove=e=>send(0,e);
      el.onpointerup=e=>send(2,e);
      el.onpointercancel=e=>send(11,e);
      el.onpointerleave=e=>send(4,e);
    }
    root.append(el);
    elements.set(id,el);
    return el;
  }
  function surface(el,x,y,w,h) {
    if (backend==='webgpu' && !requested) {
      requested=true;
      import('./gpu.js').then(({requestGraphics})=>requestGraphics(lose)).then(device=>{
        if (disposed) device?.destroy();
        else if (device) { graphics=device; resetLayers(); }
      }).catch(error=>console.warn('WebGPU unavailable',error));
    }
    const width=Math.max(1,Math.round(w*scale)), height=Math.max(1,Math.round(h*scale));
    if (el.width!==width) el.width=width;
    if (el.height!==height) el.height=height;
    if (graphics) {
      el.dataset.backend='webgpu';
      return graphics.begin(el,x,y,scale,read);
    }
    el.dataset.backend='canvas2d';
    const ctx=el.getContext('2d');
    ctx.reset();
    ctx.setTransform(scale,0,0,scale,-x*scale,-y*scale);
    ctx.save();
    return renderer(ctx,read);
  }
  function resetLayers() {
    for (const [id,el] of elements) if (el.tagName==='CANVAS') {
      el.remove(); elements.delete(id);
    }
    schedule();
  }
  function lose() {
    if (disposed) return;
    graphics?.destroy();
    graphics=null;
    resetLayers();
  }
  function write_location(p,n,replace) {
    const path=read(p,n);
    if (!path.startsWith('/') || path.includes('#')) return;
    const hash='#'+path;
    if (location.hash===hash) return;
    if (replace) history.replaceState(history.state,'',hash);
    else history.pushState(null,'',hash);
  }
  function restoreLocation() {
    const data=encoder.encode(location.hash.slice(1)||'/');
    if (data.length>8192) return;
    bytes(api.input_buffer(),data.length).set(data);
    api.navigate(data.length);
    schedule();
  }
  function configure(title,dark) {
    if (title) {
      const data=new Uint8Array(api.memory.buffer,title);
      root.setAttribute('aria-label',decoder.decode(data.subarray(0,data.indexOf(0))));
    }
    root.classList.toggle('dark',!!dark);
  }
  function position(id,tag,kind,x,y,w,h,cx,cy,cw,ch) {
    let el=elements.get(id);
    if (el?.localName!==tag || el.dataset.kind!==kind) {
      if (el) graphics?.release(el);
      el?.remove(); el=create(tag,id,kind); el.dataset.kind=kind; el.dataset.node=String(id);
    }
    seen.add(id);
    if (root.children[order]!==el) {
      if (root.moveBefore) root.moveBefore(el,root.children[order]);
      else root.insertBefore(el,root.children[order]);
    }
    order++;
    Object.assign(el.style,{left:px(x),top:px(y),width:px(Math.max(w,0)),height:px(Math.max(h,0)),
      clipPath:'inset('+[cy-y,x+w-cx-cw,y+h-cy-ch,cx-x].map(v=>px(Math.max(0,v))).join(' ')+')'});
    el.inert=cw<=0 || ch<=0;
    return el;
  }
  // Measure with the browser editor itself, including word breaks and its
  // trailing empty line. Never resize the live selection during measurement.
  const probe=document.createElement('textarea');
  probe.tabIndex=-1;
  probe.setAttribute('aria-hidden','true');
  function textarea_rows(p,n,width,size,line,face) {
    if (!probe.isConnected) document.body.append(probe);
    Object.assign(probe.style,{position:'fixed',left:'0',top:'0',visibility:'hidden',pointerEvents:'none',height:'0px',
      minHeight:'0',boxSizing:'border-box',border:'1px solid transparent',letterSpacing:'normal',
      width:px(width),padding:'5px 8px',fontSize:px(size),lineHeight:px(line),
      fontFamily:fontFamily(face),fontWeight:fontWeight(face),overflow:'hidden'});
    probe.value=read(p,n);
    return Math.max(1,Math.round((probe.scrollHeight-10)/line));
  }
  function node(id,parent,index,hint,x,y,w,h,cx,cy,cw,ch,size,value,p,n,pp,pn,flags,
                step,limit,fill,ink,border,radius,help,hn,face,line,menu,active,shadow,elevation,borderWidth,identity,identityLen,dividerThickness) {
    const kind=kinds[index], label=read(p,n), enabled=!!(flags&1), selected=!!(flags&2);
    if (!kind) throw Error('Unsupported CNC widget kind '+index);
    if (hint===1 && flags&8) throw Error('Custom painting requires a Canvas surface');
    const inherited=layers.get(parent);
    // Break drawing at a native overlay. Later siblings receive a new layer
    // so a later canvas widget cannot be hidden behind the overlay.
    const decorated=!!(flags&8192);
    const canvas=!!(decorated || hint===2 || (hint===0 && (inherited || flags&8)));
    if (!canvas || kind==='Text_Field') contiguous=null;
    const bounds=[x,y,w,h,cx,cy,cw,ch];
    const mask=flags&32?null:masks.get(parent);
    if (flags&524288) masks.set(id,{x,y,w,h,radius});
    else if (mask) masks.set(id,mask);
    function maskChild(element) {
      element.style.clip='';
      if (!mask) return;
      const edges=[mask.y-y,x+w-mask.x-mask.w,y+h-mask.y-mask.h,mask.x-x];
      element.style.clipPath='inset('+edges.map(px).join(' ')+' round '+px(mask.radius)+')';
      element.style.clip='rect('+[cy-y,cx+cw-x,cy+ch-y,cx-x].map(px).join(',')+')';
    }
    const tag=kind==='Text_Field' && flags&4?'textarea':tags[kind]||'div';
    const interactive=['button','input','textarea','label'].includes(tag)||kind==='Divider';
    let el;
    if (canvas && kind!=='Text_Field') {
      if (inherited && contiguous===inherited) current=inherited;
      else {
        const layer=position('canvas:'+id,'canvas',kind,...bounds);
        maskChild(layer);
        layer.setAttribute('aria-hidden',String(decorated));
        layer.setAttribute('aria-label',label||kind);
        layer.inert ||= !!(flags&128);
        current=surface(layer,x,y,w,h);
      }
      contiguous=current;
      layers.set(id,current);
      if (!interactive && !(flags&32)) return true;
    }
    el=position(id,tag,kind,...bounds);
    if (identityLen) el.dataset.cncId=read(identity,identityLen);
    else delete el.dataset.cncId;
    el.toggleAttribute('data-wrapped',kind==='Text' && !!(flags&16));
    const panel=!!(flags&262144);
    el.style.boxShadow=panel && elevation>0?`0 ${px(elevation/2)} ${px(elevation)} ${rgba(shadow)}`:'';
    el.style.borderStyle=panel?'solid':'';
    el.style.borderWidth=panel?px(Math.max(0,borderWidth)):'';
    if (panel && elevation>0) {
      const pad=2*elevation;
      el.style.clipPath='inset('+[cy-y,x+w-cx-cw,y+h-cy-ch,cx-x].map(v=>px(v>0?v:-pad)).join(' ')+')';
    }
    maskChild(el);
    if (flags&1048576 && w>0 && h>0 && el.contains(document.activeElement)) el.inert=false;
    el.inert ||= !!(flags&128);
    if (flags&131072) focused=tag==='label'?el.firstChild:el;
    if (menu) {
      const prefix=groupPrefix+'-option-';
      if (kind==='Text_Field') {
        el.setAttribute('role','combobox');
        el.setAttribute('aria-expanded','true');
        el.setAttribute('aria-controls',prefix+menu);
        if (active) el.setAttribute('aria-activedescendant',prefix+active);
        else el.removeAttribute('aria-activedescendant');
      } else {
        el.id=prefix+id;
        el.setAttribute('role',id===menu?'listbox':'option');
        el.tabIndex=-1;
        if (id!==menu) el.setAttribute('aria-selected',String(selected));
      }
    } else if (['combobox','option','listbox'].includes(el.getAttribute('role'))) {
      for (const name of ['role','aria-expanded','aria-controls','aria-activedescendant','aria-selected','tabindex','id']) el.removeAttribute(name);
    }
    el.toggleAttribute('data-proxy',!!canvas && kind!=='Text_Field');
    el.toggleAttribute('data-decorated',decorated);
    el.toggleAttribute('data-autosize',!!(flags&32768));
    el.style.fontFamily=face || flags&32768 ? fontFamily(face) : '';
    el.style.fontWeight=face?fontWeight(face):'';
    if (kind==='Divider') {
      const half=px(dividerThickness/2);
      el.style.backgroundImage=`linear-gradient(90deg,transparent calc(50% - ${half}),${rgba(ink)} calc(50% - ${half}) calc(50% + ${half}),transparent calc(50% + ${half}))`;
    }
    el.style.lineHeight=(line || flags&32768) ? px(Math.max(line,size*1.3)) : '';
    el.toggleAttribute('data-scroll',!!(flags&512));
    el.toggleAttribute('data-code',!!(flags&4096));
    el.toggleAttribute('data-shade',!!(flags&32 && flags&64));
    if (flags&32) {
      modal=el;
      el.setAttribute('role','dialog');
      el.setAttribute('aria-modal','true');
      el.setAttribute('aria-label',label||'Dialog');
    }
    popup ||= !!(flags&256);
    if (flags&512 && !menu) el.tabIndex=0;
    else if (flags&32) el.tabIndex=-1;
    el.toggleAttribute('data-drag',!!(flags&1024) || kind==='Divider');
    el.oncontextmenu=flags&2048?e=>{e.preventDefault();send(1,e);}:null;
    el.title=read(help,hn);
    Object.assign(el.style,{fontSize:px(size),whiteSpace:flags&16?'pre-wrap':'',
      color:rgba(ink),backgroundColor:rgba(fill),borderColor:rgba(border),borderRadius:px(radius)});
    if (tag==='label') {
      el.firstChild.checked=selected;
      el.firstChild.disabled=!enabled;
      if (kind==='Radio') el.firstChild.name=groupPrefix+parent;
      el.lastChild.data=label;
    } else if (kind==='Text_Field') {
      el.placeholder=read(pp,pn);
      el.setAttribute('aria-label',el.placeholder||'Text');
      if (!el.composing && el.value!==label) el.value=label;
      el.disabled=!enabled;
      el.inputMode=limit?'numeric':'text';
    } else if (kind==='Slider' || kind==='Divider') {
      el.setAttribute('aria-label',label||kind);
      if (kind==='Slider') {
        el.step=step||'any'; el.value=value; el.disabled=!enabled;
      } else {
        el.tabIndex=enabled && !el.inert?0:-1;
        if (el.inert || !enabled) { el.removeAttribute('role'); el.onkeydown=null; return false; }
        el.setAttribute('role','separator');
        el.setAttribute('aria-orientation','vertical');
        el.setAttribute('aria-valuenow',Math.round(value*100));
        el.onkeydown=e=>{
          const next={ArrowLeft:value-(step||.05),ArrowRight:value+(step||.05),Home:0,End:1}[e.key];
          if (next===undefined) return;
          e.preventDefault();api.action(id,-2,next);schedule();
        };
      }
    } else if (tag==='progress') {
      el.value=value; el.setAttribute('aria-label',label||'Progress');
    } else {
      const visible=tag==='button' && (decorated || flags&16384) ? '' : label;
      if (tag!=='div' && el.textContent!==visible) el.textContent=visible;
      if (tag==='button') {
        el.setAttribute('aria-label',label);
        el.disabled=!enabled;
        if (kind==='Tab') {
          el.setAttribute('role','tab');
          el.setAttribute('aria-selected',String(selected));
          el.tabIndex=selected?0:-1;
          el.dataset.group=String(parent);
          el.id=groupPrefix+'-'+id;
          if (!tabGroups.has(parent)) tabGroups.set(parent,[]);
          tabGroups.get(parent).push(el.id);
        } else if (selected && !menu) el.setAttribute('aria-pressed','true');
        else el.removeAttribute('aria-pressed');
      }
    }
    return !!canvas && kind!=='Text_Field';
  }
  function controls() {
    return [...root.querySelectorAll('button,input,textarea,[tabindex="0"]')].filter(
      el=>el.tabIndex>=0 && !el.disabled && !el.closest('[inert]'));
  }
  function focusModal() {
    if (modal) {
      const owned=[];
      for (let el=modal.nextElementSibling;el;el=el.nextElementSibling) {
        if (!el.id) el.id=groupPrefix+'-'+el.dataset.node;
        owned.push(el.id);
      }
      modal.setAttribute('aria-owns',owned.join(' '));
    }
    const target=focused || (modal && modal!==previousModal ? controls()[0]||modal : null);
    if (target && target!==document.activeElement && !target.closest('[inert]')) target.focus({preventScroll:true});
    previousModal=modal;
  }
  root.addEventListener('focusin',e=>{
    const el=e.target.closest('[data-node]');
    if (el && !painting && !el.dataset.node.startsWith('canvas:') && api.action(BigInt(el.dataset.node),-3,0)) schedule();
  },listeners);
  root.addEventListener('focusout',e=>{
    if (api && !painting && !modal && !root.contains(e.relatedTarget) && api.action(0n,-3,0)) schedule();
  },listeners);
  root.addEventListener('keydown',e=>{
    if (e.isComposing || e.target.composing || e.keyCode===229) return;
    if (e.target.getAttribute('role')==='combobox') {
      const key={ArrowUp:14,ArrowDown:15,Enter:2,Escape:4}[e.key];
      if (key===2 && e.repeat) { e.preventDefault(); return; }
      if (key && send(6,e,key)) { e.preventDefault(); return; }
    }
    if (e.key==='Escape' && (modal||popup)) {
      if (send(6,e,4)) e.preventDefault();
    } else if (e.key==='Tab' && modal) {
      const items=controls();
      const i=items.indexOf(document.activeElement);
      e.preventDefault();
      items[(i+(e.shiftKey?-1:1)+items.length)%items.length]?.focus();
    } else if (e.target.dataset.group && ['ArrowLeft','ArrowRight'].includes(e.key)) {
      const group=[...root.querySelectorAll('button[data-group]')].filter(el=>
        el.dataset.group===e.target.dataset.group && !el.disabled && !el.inert);
      const next=group[(group.indexOf(e.target)+(e.key==='ArrowLeft'?-1:1)+group.length)%group.length];
      e.preventDefault();next?.focus();next?.click();
    } else if (e.target.hasAttribute('data-scroll')) {
      const key=['','','','','','','','Home','End','PageUp','PageDown'].indexOf(e.key);
      if (key>0 && send(6,e,key)) e.preventDefault();
    }
  },listeners);
  root.addEventListener('wheel',e=>{
    if (e.target.closest('textarea') || e.ctrlKey) return;
    if (send(5,e,0,e.deltaY*(e.deltaMode===1?16:e.deltaMode===2?root.clientHeight:1))) e.preventDefault();
  },{...listeners,passive:false});
  root.addEventListener('pointerdown',e=>{
    if (e.target.tagName==='CANVAS') return;
    if (e.target.hasAttribute('data-drag')) {
      drag={el:e.target,x:e.clientX,y:e.clientY};
      e.target.setPointerCapture(e.pointerId);
    } else if ((modal||popup) && !e.target.closest('button,input,textarea,label')) {
      send(1,e);send(2,e);
    }
    if (e.pointerType==='touch') scrollTouch=e.clientY;
  },listeners);
  root.addEventListener('pointermove',e=>{
    if (e.target.tagName==='CANVAS') return;
    if (drag && !drag.moved && Math.abs(e.clientX-drag.x)>3) {
      drag.moved=true;send(1,{clientX:drag.x,clientY:drag.y});
    }
    if (scrollTouch!=null && e.pointerType==='touch' && !drag) {
      send(5,e,0,scrollTouch-e.clientY);scrollTouch=e.clientY;
    } else send(0,e);
  },listeners);
  root.addEventListener('pointerup',e=>{
    if (drag && !drag.moved && drag.el.dataset.kind==='Divider') {
      send(1,e);send(2,e);
    }
    if (drag?.moved) {
      send(2,e);
      const target=drag.el, suppress=e=>e.stopImmediatePropagation();
      target.addEventListener('click',suppress,{once:true,capture:true});
      setTimeout(()=>target.removeEventListener('click',suppress,true),0);
    }
    drag=null;scrollTouch=null;
  },listeners);
  root.addEventListener('pointercancel',e=>{drag=null;scrollTouch=null;send(11,e);},listeners);
  root.addEventListener('pointerleave',e=>send(4,e),listeners);
  function paint(ms) {
    pending=0; order=0; focused=null; modal=null; popup=false;
    const start=performance.now();
    masks.clear(); layers.clear(); seen.clear(); tabGroups.clear(); contiguous=null;
    scale=Math.min(devicePixelRatio||1,3);
    let animate;
    try {
      painting=true;
      animate=api.draw(root.clientWidth,root.clientHeight,scale,motion.matches?0:ms);
      for (const layer of new Set(layers.values())) layer.finish?.();
    } catch (error) {
      if (!graphics) throw error;
      console.warn('Falling back to Canvas 2D',error);
      lose();
      return;
    } finally { painting=false; }
    for (const [id,el] of elements) if (!seen.has(id)) { graphics?.release(el); el.remove(); elements.delete(id); }
    for (const [parent,tabs] of tabGroups) {
      const group=elements.get(parent);
      if (!group) continue;
      group.setAttribute('role','tablist');
      group.setAttribute('aria-owns',tabs.join(' '));
    }
    focusModal();
    frame(performance.now()-start);
    // Hosts suppress animation under reduced motion but may request a layout refresh.
    if (animate) schedule();
  }
  const response=await fetch(wasm);
  if (!response.ok) throw Error('Cannot load '+wasm);
  const {instance}=await WebAssembly.instantiate(await response.arrayBuffer(),{
    cnc:{configure,write_location,node,textarea_rows,effect,system_dark:()=>scheme.matches,reduced_motion:()=>motion.matches,box:(...a)=>current.box(...a),clip:(...a)=>current.clip(...a),
      label:(...a)=>(a[9]?current:measure).label(...a),edit(){},caret(){}},
    odin_env:{tick_now:()=>performance.now(),sin:Math.sin,cos:Math.cos,exp:Math.exp,
      rand_bytes:(p,n)=>crypto.getRandomValues(bytes(p,n)),
      write:(fd,p,n)=>{console[fd===2?'error':'log'](read(p,n));return n;}}
  });
  api=instance.exports;
  api._start();
  if (api.routing_enabled?.()) {
    restoreLocation();
    window.addEventListener('hashchange',restoreLocation,listeners);
  }
  ready(api,schedule);
  document.fonts.addEventListener('loadingdone',schedule,listeners);
  motion.addEventListener('change',schedule,listeners);
  scheme.addEventListener('change',schedule,listeners);
  await document.fonts.load('16px "CNC Atkinson"');
  const observer=new ResizeObserver(schedule);
  observer.observe(root);
  schedule();
  return ()=>{ disposed=true; probe.remove(); abort.abort(); observer.disconnect(); cancelAnimationFrame(pending);
    graphics?.destroy(); api.dispose?.(); api=null; root.replaceChildren(); elements.clear(); layers.clear(); };
}
