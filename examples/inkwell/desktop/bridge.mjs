// The official CLI owns OAuth, token refresh and Markdown conversion.
import {spawn, spawnSync} from 'node:child_process';
import {readFileSync, mkdtempSync, writeFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const site = new URL(process.env.INKWELL_URL || 'http://127.0.0.1:4321');
const local = ['localhost','127.0.0.1'].includes(site.hostname);
const cli = fileURLToPath(new URL('../web/node_modules/.bin/emdash',import.meta.url));
const env = {...process.env, NO_COLOR:'1'};
delete env.EMDASH_TOKEN;
delete env.EMDASH_HEADERS;
const args = ['--url',site.origin];
const req = JSON.parse(readFileSync(0,'utf8'));

function run(...command) {
  const r = spawnSync(cli,[...command,...args,'--json'],{env,encoding:'utf8',timeout:30000,maxBuffer:8388608});
  if (r.status !== 0) {
    const detail = r.stderr || '';
    if (/setup wizard|setup required/i.test(detail)) throw Error('Finish setup in EmDash Admin first.');
    if (/conflict|modified|stale|revision mismatch/i.test(detail)) throw Error('Revision changed. Copy your edits before reloading.');
    if (/unauthorized|authentication|expired|token/i.test(detail)) throw Error('Session expired. Sign in again.');
    throw Error('EmDash request failed. Check the server and your permissions.');
  }
  return JSON.parse(r.stdout);
}

function login() {
  return new Promise((resolve,reject)=>{
    const p = spawn(cli,['login',...args],{env,timeout:600000});
    let text='',shown=false;
    function observe(chunk) {
      text += chunk;
      const code = text.match(/Enter code:\s*([A-Z0-9-]+)\s/i)?.[1];
      if (!shown && code) {
        shown=true;
        spawn('/usr/bin/osascript',['-e','display dialog "Enter this code in EmDash" & return & "' + code + '" buttons {"OK"} default button "OK" with title "Inkwell" giving up after 180'],{stdio:'ignore'}).unref();
      }
    }
    p.stdout.on('data',observe);
    p.stderr.on('data',observe);
    p.on('error',reject);
    p.on('close',status=>status===0?resolve():reject(Error('Sign in was cancelled or expired.')));
  });
}

async function execute() {
  if (!local && site.protocol !== 'https:') throw Error('Use HTTPS for a remote blog.');
  const {action,id,rev,title,body,dev} = req;
  if(action==='admin'||action==='blog'){
    const path=action==='admin'?'/_emdash/admin':'/';
    if(spawnSync('/usr/bin/open',[site.origin+path]).status!==0) throw Error('Cannot open browser.');
    return {};
  }
  if(action==='logout'){
    if(!dev && spawnSync(cli,['logout',...args],{env,timeout:15000}).status!==0) throw Error('Sign out failed.');
    return {};
  }
  if(action==='login') await login();
  if(dev && !local) throw Error('Local mode only supports localhost.');
  if(!dev){
    const me=run('whoami');
    if(me.authMethod!=='stored') throw Error('Sign in through the browser first.');
  }
  const content=(op,...params)=>run('content',op,'posts',...params);
  if(id && !/^[A-Z0-9]{26}$/i.test(id)) throw Error('Invalid post ID.');
  let post, note='';
  if(action==='get') post=content('get',id);
  if(action==='save'){
    if(!title.trim()) throw Error('Give the post a title first.');
    if(id && !rev) throw Error('Reload the draft first.');
    if(id){
      const prior=content('get',id,'--raw');
      if(prior._rev!==rev) throw Error('Post changed. Copy your edits and reload.');
      const blocks=prior.data.content || [];
      if(!Array.isArray(blocks) || blocks.some(b=>b._type!=='block' ||
         b.children?.some(span=>span._type!=='span') ||
         b.markDefs?.some(mark=>mark._type!=='link'))){
        throw Error('Rich content detected. Edit in EmDash Admin to preserve formatting.');
      }
    }
    const dir=mkdtempSync(join(tmpdir(),'inkwell-'));
    try {
      const file=join(dir,'draft.json');
      writeFileSync(file,JSON.stringify({title,content:body}),{mode:0o600});
      post=id?content('update',id,'--rev',rev,'--draft','--file',file):content('create','--draft','--file',file);
      // A published post can have a separate pending revision.
      if(post.draftRevisionId){
        post.data={title,content:body};
      }
      note='Draft saved';
    }finally{rmSync(dir,{recursive:true,force:true});}
  }
  if(action==='publish'){
    if(!id || !rev || content('get',id)._rev!==rev) throw Error('Post changed. Reload before publishing.');
    content('publish',id);
    note='Published';
  }
  const result={note};
  if(action==='publish'){
    try{result.rev=content('get',id)._rev;}
    catch{result.note='Published. Reopen the post to edit.';}
  }
  if(post){
    result.id=post.id; result.rev=post._rev; result.title=post.data.title;
    result.body=post.data.content || '';
    if(typeof result.body!=='string') throw Error('Open this content in EmDash Admin.');
    result.status=post.draftRevisionId ? 'draft' : post.status;
  }
  if(action!=='get'){
    try{
      let cursor;
      result.posts=[];
      do {
        const page=content('list','--limit','100',...(cursor?['--cursor',cursor]:[]));
        for(const item of page.items) result.posts.push({id:item.id,title:item.title||item.slug,status:item.status});
        cursor=page.nextCursor;
      }while(cursor);
    }catch(e){
      if(!note) throw e;
      result.note=note+' · Refresh list';
      delete result.posts;
    }
  }
  return result;
}
try {console.log(JSON.stringify(await execute()));}
catch(e){console.log(JSON.stringify({error:e instanceof SyntaxError?'Unexpected EmDash response.':e.message}));}
