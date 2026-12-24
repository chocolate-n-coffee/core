// Refresh the checked-in web previews from a CNC_DEV build of Workbench.
// Ordinary Astro builds don't need Odin, SDL or access to the desktop.
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import sharp from 'sharp';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const web = join(root, 'apps/web');
const read = path => readFileSync(join(root, path), 'utf8');
const binary = join(root, 'build/web-gallery');
const sources = ['primitives','widget','editors','controls','composition','panels','visuals','messages','overlay','data','desktop']
  .map(file => 'packages/application/' + file + '.odin').concat('packages/cnc_app/desktop.odin');
const apis = sources.map(file => [file,read(file)]);
const names = new Map([...read('docs/COMPONENTS.md').matchAll(/^\| (.+?) \| `(\w+)` \| /gm)].map(m => [m[1],m[2]]));
const examples = [...read('apps/workbench/examples.odin').matchAll(/^\s*\{"([^"]+)", "([^"]+)", \d+\},/gm)];
if (!examples.length || examples.length !== names.size) throw Error('Sync docs/COMPONENTS.md and Workbench examples first.');
const output = join(web,'public/gallery');
const temp = mkdtempSync(join(tmpdir(),'cnc-web-'));
const catalog = [];
try {
  mkdirSync(join(temp,'build'));
  mkdirSync(output,{recursive:true});
  execFileSync('python3',['packages/platform/macos/build.py','build','apps/workbench','-define:CNC_DEV=true','-out:'+binary],{cwd:root,stdio:'inherit'});
  for (const [,name,help] of examples) {
    const slug = name.toLowerCase().replaceAll(' ','-');
    const api = names.get(name);
    const definition = apis.find(([,text]) => text.includes('\n'+api+' :: '));
    if (!definition) throw Error('Missing API for '+name);
    const [file, text] = definition;
    const implementation = api === 'file_picker' ? read('packages/cnc_ui/native_dialog.odin') : text;
    const symbol = api === 'file_picker' ? 'show_surface_file_dialog' : api;
    const signature = implementation.slice(implementation.indexOf('\n'+symbol+' :: ')+1)
      .split(/ \{\n|\n(?=\S)/)[0].replace(/\s+/g,' ').replace(symbol,api);
    for (const theme of ['light','dark']) {
      const args = ['--preview','click=Components','click=Find component','type='+name,'click='+name];
      if (theme==='dark') args.push('click=Dark theme');
      const { nodes } = JSON.parse(execFileSync(binary,[...args,'screenshot'],{cwd:temp,encoding:'utf8'}));
      const anchor = nodes.findIndex(n=>n.label==='Reset example');
      const preview = nodes[anchor+2];
      const code = nodes[nodes.findIndex(n=>n.label==='apps/workbench/examples.odin')+1].label;
      if (anchor<0 || !preview || !code.includes('return ')) throw Error('Unexpected preview layout for '+name);
      const {x,y,w,h} = preview.bounds;
      await sharp(join(temp,'build/preview.png')).extract({left:x,top:y,width:w,height:h})
        .png().toFile(join(output,slug+'-'+theme+'.png'));
      if (theme==='light') catalog.push({name,slug,api,help,signature,file,code:code.replaceAll('\n\t\t','\n'),width:w,height:h});
    }
  }
  writeFileSync(join(web,'src/gallery.json'),JSON.stringify(catalog,null,2)+'\n');
  console.log('Exported',catalog.length,'components in both themes.');
} finally {
  rmSync(temp,{recursive:true,force:true});
}
