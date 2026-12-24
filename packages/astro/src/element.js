import wasm from '../dist/cnc.wasm?url';
import {mount} from '../dist/runtime.js';

const variants=['default','primary','outline','danger','ghost'];
const dateString=n=>String(n).padStart(8,'0').replace(/(....)(..)(..)/,'$1-$2-$3');

class CncHost extends HTMLElement {
  connectedCallback() {
    const host=document.createElement('div');
    const {widget,label,value,disabled,variant,backend,src}=this.dataset;
    host.style.height='100%';
    host.setAttribute('role','group');
    this.append(host);
    this.host=host;
    let api,selected=value;
    const emit=(name,detail)=>this.dispatchEvent(new CustomEvent('cnc:'+name,{detail,bubbles:true}));
    if(widget==='button') host.addEventListener('click',event=>{
      if(event.target.closest('button:enabled')) emit('press',{label});
    });
    mount(host,{
      wasm:src||wasm,backend,
      ready(exports) {
        api=exports;
        if(widget==='app') return;
        const data=new TextEncoder().encode(label);
        if(data.length>8192) throw Error('CNC label is too long');
        new Uint8Array(api.memory.buffer,api.input_buffer(),data.length).set(data);
        const parts=(value||'2000-01-01').split('-').map(Number);
        api.initialize(widget==='calendar',disabled==='true',variants.indexOf(variant),data.length,...parts);
      },
      frame:()=>{
        if(this.host!==host) return;
        host.setAttribute('aria-label',label);
        if(!this.hasAttribute('data-ready')){
          this.setAttribute('data-ready','');
          emit('ready',{widget});
        }
        if(widget!=='calendar') return;
        const next=dateString(api.selected_date());
        if(next!==selected){
          selected=next;
          this.dataset.value=next;
          emit('change',{value:next});
        }
      }
    }).then(dispose=>{
      if(this.host===host) this.dispose=dispose;
      else dispose();
    }).catch(error=>{
      if(this.host!==host) return;
      host.remove();
      emit('error',{error});
      console.error(error);
    });
  }
  disconnectedCallback() {
    this.dispose?.();
    this.dispose=null;
    this.host?.remove();
    this.host=null;
    this.removeAttribute('data-ready');
  }
}
if(!customElements.get('cnc-astro-host')) customElements.define('cnc-astro-host',CncHost);
