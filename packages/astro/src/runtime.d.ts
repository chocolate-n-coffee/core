export interface HostOptions {
  wasm?: string | URL;
  backend?: 'canvas2d' | 'webgpu';
  effect?: (command: number) => void;
  ready?: (api: WebAssembly.Exports, schedule: () => void) => void;
  frame?: (duration: number) => void;
}
export function mount(root: HTMLElement, options?: HostOptions): Promise<() => void>;
