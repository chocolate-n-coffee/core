import {renderer} from './canvas.js';

// One instance per primitive. Rectangles are shaded analytically. Text uses
// browser shaping and a per-surface atlas so it keeps the 2D font metrics.
const shader = `
struct Item {
  rect: vec4f,
  clip: vec4f,
  color: vec4f,
  params: vec4f,
  viewport: vec4f,
}
@group(0) @binding(0) var<storage,read> items: array<Item>;
@group(0) @binding(1) var atlas: texture_2d<f32>;
struct Vertex {
  @builtin(position) position: vec4f,
  @location(0) @interpolate(flat) index: u32,
}
@vertex fn vs(@builtin(vertex_index) v:u32,@builtin(instance_index) i:u32) -> Vertex {
  let item=items[i];
  let corner=array<vec2f,6>(vec2f(0,0),vec2f(1,0),vec2f(0,1),
    vec2f(0,1),vec2f(1,0),vec2f(1,1))[v];
  let pad=item.params.y*0.5+1.0;
  let p=item.rect.xy-pad+corner*(item.rect.zw+2.0*pad);
  return Vertex(vec4f(p/item.viewport.xy*vec2f(2,-2)+vec2f(-1,1),0,1),i);
}
@fragment fn fs(in:Vertex) -> @location(0) vec4f {
  let item=items[in.index];
  let p=in.position.xy;
  if (any(p<item.clip.xy) || any(p>=item.clip.zw)) {discard;}
  if (item.params.z>0.0) {
    let local=p-item.rect.xy;
    if (any(local<vec2f(0)) || any(local>=item.rect.zw)) {discard;}
    let texel=textureLoad(atlas,vec2i(local)+vec2i(0,i32(item.params.w)),0);
    return vec4f(texel.rgb*texel.a,texel.a);
  }
  let halfSize=item.rect.zw*0.5;
  let radius=min(item.params.x,min(halfSize.x,halfSize.y));
  let q=abs(p-item.rect.xy-halfSize)-halfSize+radius;
  let dist=length(max(q,vec2f(0)))+min(max(q.x,q.y),0.0)-radius;
  let edge=select(dist,abs(dist)-item.params.y*0.5,item.params.y>0.0);
  let alpha=item.color.a*clamp(0.5-edge,0.0,1.0);
  return vec4f(item.color.rgb*alpha,alpha);
}`;

export async function requestGraphics(lost) {
  let device;
  try {
    const adapter=await navigator.gpu?.requestAdapter();
    if (!adapter) return null;
    device=await adapter.requestDevice();
    const format=navigator.gpu.getPreferredCanvasFormat();
    const module=device.createShaderModule({code:shader});
    const blend={srcFactor:'one',dstFactor:'one-minus-src-alpha'};
    const pipeline=await device.createRenderPipelineAsync({
      layout:'auto',vertex:{module,entryPoint:'vs'},
      fragment:{module,entryPoint:'fs',targets:[{format,blend:{color:blend,alpha:blend}}]}
    });
    let closed=false;
    device.lost.then(()=>{if (!closed) lost();});
    device.addEventListener('uncapturederror',e=>{
      if (!closed) { console.warn(e.error.message); lost(); }
    });
    const contexts=new Map();
    return {
      destroy(){closed=true;contexts.clear();device.destroy();},
      release(canvas) {
        const saved=contexts.get(canvas);
        if (!saved) return;
        saved.buffer?.destroy(); saved.texture?.destroy();
        saved.ctx.unconfigure(); contexts.delete(canvas);
      },
      begin(canvas,x,y,scale,read) {
        let saved=contexts.get(canvas);
        if (!saved) {
          const ctx=canvas.getContext('webgpu');
          if (!ctx) throw Error('GPU canvas unavailable');
          ctx.configure({device,format,alphaMode:'premultiplied'});
          saved={ctx}; contexts.set(canvas,saved);
        }
        return batch(device,pipeline,saved,x,y,scale,read);
      }
    };
  } catch (error) {
    device?.destroy();
    console.warn('WebGPU initialization failed',error);
    return null;
  }
}

function batch(device,pipeline,saved,left,top,scale,read) {
  const {ctx}=saved;
  const {width,height}=ctx.canvas;
  const data=[], labels=[];
  const full=[0,0,width,height];
  let clip=full, rows=0, columns=1;
  const X=x=>(x-left)*scale, Y=y=>(y-top)*scale;
  return {
    clip(x,y,w,h) {
      clip=w<0?full:[X(x),Y(y),X(x+w),Y(y+h)];
    },
    box(x,y,w,h,r,stroke,c) {
      if (w<=0||h<=0) return;
      data.push(X(x),Y(y),w*scale,h*scale,...clip,(c&255)/255,(c>>>8&255)/255,
        (c>>>16&255)/255,(c>>>24)/255,r*scale,stroke*scale,0,0,width,height,0,0);
    },
    label(p,n,x,y,size,w,h,color,wrap,paint,face) {
      const sx=Math.floor(Math.max(0,clip[0],X(x))), sy=Math.floor(Math.max(0,clip[1],Y(y)));
      const sw=Math.ceil(Math.min(width,clip[2],X(x+w)))-sx;
      const sh=Math.ceil(Math.min(height,clip[3],Y(y+h)))-sy;
      if (sw<=0||sh<=0) return 0;
      data.push(sx,sy,sw,sh,...clip,0,0,0,0,0,0,1,rows,width,height,0,0);
      labels.push({text:read(p,n),dx:X(x)-sx,dy:Y(y)-sy+rows,rows,sw,sh,size,w,h,color,wrap,face});
      rows+=sh;
      columns=Math.max(columns,sw);
      return sh/scale;
    },
    finish() {
      if (Math.max(rows,columns)>device.limits.maxTextureDimension2D) throw Error('Text atlas too large');
      const height=Math.max(1,rows);
      if (!saved.texture || columns!==saved.texture.width || height!==saved.texture.height) {
        saved.texture?.destroy();
        saved.texture=device.createTexture({size:[columns,height],format:'rgba8unorm',
          usage:GPUTextureUsage.COPY_DST|GPUTextureUsage.TEXTURE_BINDING});
        saved.atlas=new OffscreenCanvas(columns,height);
        saved.group=saved.textKey=null;
      }
      const texture=saved.texture;
      const textKey=JSON.stringify([scale,labels]);
      if (rows && textKey!==saved.textKey) {
        const c=saved.atlas.getContext('2d',{willReadFrequently:true});
        c.clearRect(0,0,columns,rows);
        for (const line of labels) {
          c.save(); c.beginPath(); c.rect(0,line.rows,line.sw,line.sh); c.clip();
          c.setTransform(scale,0,0,scale,line.dx,line.dy);
          renderer(c,()=>line.text).label(0,0,0,0,line.size,line.w,line.h,line.color,line.wrap,true,line.face);
          c.restore();
        }
        device.queue.writeTexture({texture},c.getImageData(0,0,columns,rows).data,
          {bytesPerRow:columns*4},[columns,rows]);
      }
      saved.textKey=textKey;
      if (!saved.buffer || data.length*4>saved.buffer.size) {
        saved.buffer?.destroy();
        saved.buffer=device.createBuffer({size:2**Math.ceil(Math.log2(Math.max(80,data.length*4))),
          usage:GPUBufferUsage.STORAGE|GPUBufferUsage.COPY_DST});
        saved.group=null;
      }
      const buffer=saved.buffer;
      if (data.length) device.queue.writeBuffer(buffer,0,new Float32Array(data));
      const group=saved.group??=device.createBindGroup({layout:pipeline.getBindGroupLayout(0),entries:[
        {binding:0,resource:{buffer}},{binding:1,resource:texture.createView()}]});
      const encoder=device.createCommandEncoder();
      const pass=encoder.beginRenderPass({colorAttachments:[{view:ctx.getCurrentTexture().createView(),
        loadOp:'clear',clearValue:[0,0,0,0],storeOp:'store'}]});
      pass.setPipeline(pipeline);
      pass.setBindGroup(0,group);
      pass.draw(6,data.length/20);
      pass.end();
      device.queue.submit([encoder.finish()]);
    }
  };
}
