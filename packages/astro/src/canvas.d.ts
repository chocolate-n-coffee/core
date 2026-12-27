export function rgba(value: number): string;
export function renderer(
  ctx: CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D,
  read: (pointer: number, length: number) => string,
): {
  box(x: number,y: number,w: number,h: number,r: number,stroke: number,color: number): void;
  clip(x: number,y: number,w: number,h: number): void;
  label(pointer: number,length: number,x: number,y: number,size: number,width: number,
        height: number,color: number,wrap: boolean,paint: boolean,face?: number): number;
};
