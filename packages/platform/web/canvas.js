export const rgba = v => `rgba(${v&255},${v>>>8&255},${v>>>16&255},${(v>>>24)/255})`;
export const fontFamily = face => face===2 || face===4 ? 'monospace' : '"CNC Atkinson", sans-serif';
export const fontWeight = face => face===3 || face===4 ? '700' : '400';
export function renderer(ctx, read) {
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
    label(ptr,n,x,y,size,width,height,color,wrap,paint,face) {
      const text=read(ptr,n);
      ctx.font=`${fontWeight(face)} ${size}px ${fontFamily(face)}`;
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
