import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {readFile,unlink,mkdir,rmdir,stat,writeFile} from 'node:fs/promises'
import {randomUUID} from 'node:crypto'
import {join,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {homedir} from 'node:os'
import {setTimeout as sleep} from 'node:timers/promises'
const tool=promisify(execFile)
const dir=dirname(fileURLToPath(import.meta.url)), replyDir=join(dir,'..','instant-switch')
const app=join(homedir(),'Applications','Insomnia Network Switch.app')
const lock=join(dir,'local-toggle.lock')
async function request(arg){
  const id=randomUUID(), file=join(replyDir,id+'.json')
  try{
    await tool('/usr/bin/open',['-n','-g','-j','-a',app,'--args',arg,id],{timeout:2500})
    for(let i=0;i<32;i++){
      try {return JSON.parse(await readFile(file,'utf8'))} catch{}
      await sleep(100)
    }
  } catch{}
  finally{await unlink(file).catch(()=>{})}
  return {code:'no-response'}
}
const openDiag=join(dir,'last-open-diagnostic.txt')
async function withMenu(arg){
  const first=await request(arg)
  if(first.code!=='wifi-menu-unavailable')return first
  await sleep(400)
  try{ await tool(join(dir,'open-wifi-menu'),[],{timeout:6500,env:{...process.env,PATH:'/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin'}}) }catch(e){
    await writeFile(openDiag,JSON.stringify({at:Date.now(),code:e.code,stderr:String(e.stderr||'').slice(-500)}),{mode:0o600}).catch(()=>{})
    return first
  }
  for(let i=0;i<3;i++){
    const current=await request(arg)
    if(current.code!=='wifi-menu-unavailable')return current
    await sleep(200)
  }
  return first
}
async function run(){
 let before=await withMenu('--scan')
 // Allow native discovery to populate the saved and Personal Hotspot sections.
 for(let n=0;n<4 && before.code==='listed';n++){
   const c=before.choices
   if(c?.hotspot?.selected ? c.known : c?.hotspot)break
   await sleep(650)
   before=await request('--scan')
 }
 if(before.code!=='listed')return {code:before.code}
 const onHotspot=before.choices?.hotspot?.selected===true
 const alternative=onHotspot?before.choices?.known:before.choices?.hotspot
 if(!alternative || alternative.selected)return {code:onHotspot?'no-known-network':'hotspot-not-visible'}
 const direction=onHotspot?'known':'hotspot'
 if(process.argv[2]==='--preview')return {code:'preview',direction,target:alternative.label}
 if(process.argv[2]!=='--worker-toggle')return {code:'invalid'}
 // Never dispatch twice. The helper revalidates the live selected row and its cached exact identifier.
 const dispatched=await withMenu(onHotspot?'--use-known':'--use-hotspot')
 if(dispatched.code!=='selected'&&dispatched.code!=='already-selected')return {code:dispatched.code,direction}
 // Check the resulting association; AXPress alone is not proof of a connection.
 const until=Date.now()+22500
 let confirmed=false
 do {
   await sleep(1100)
   const current=await withMenu('--scan')
   const active=onHotspot?current.choices?.known:current.choices?.hotspot
   const exact=active?.selected===true && active.id===alternative.id
   if(exact && confirmed)return {code:'connected',direction,target:alternative.label}
   confirmed=exact
 } while(Date.now()<until)
 return {code:'switch-unconfirmed',direction,target:alternative.label}
}
if (process.argv[2]==='--toggle') {
  const job='com.hamez.insomnia-local-switch.'+randomUUID()
  const file=join(dir,job+'.json')
  try {
    await sleep(350)
    await tool('/bin/launchctl',['submit','-l',job,'-o',file,'--',process.execPath,fileURLToPath(import.meta.url),'--worker-toggle'],{timeout:3500})
    for(let i=0;i<260;i++){
      try { const d=JSON.parse(await readFile(file,'utf8')); console.log(JSON.stringify(d)); process.exitCode=0; break }
      catch {}
      await sleep(200)
    }
    if(process.exitCode===undefined) console.log(JSON.stringify({code:'local-switch-timeout'}))
  }catch{ console.log(JSON.stringify({code:'local-launch-unavailable'})) }
  finally{await tool('/bin/launchctl',['remove',job],{timeout:2500}).catch(()=>{});await unlink(file).catch(()=>{})}
} else {
let held=false
try {
 try { await mkdir(lock,{mode:0o700}); held=true }
 catch { if(Date.now()-(await stat(lock)).mtimeMs>60000) {await rmdir(lock);await mkdir(lock,{mode:0o700});held=true} }
 const result=held?await run():{code:'busy'}
 if (held&&process.argv[2]==='--worker-toggle') await writeFile(join(dir,'last-toggle.json'),JSON.stringify({...result,at:Date.now()}),{mode:0o600}).catch(()=>{})
 if(held)await rmdir(lock).then(()=>{held=false}).catch(()=>{})
 console.log(JSON.stringify(result))
} catch { console.log(JSON.stringify({code:'local-helper-error'})) }
finally {if(held)await rmdir(lock).catch(()=>{})}

}
