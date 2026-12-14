import {cpSync, existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs'
import {randomBytes} from 'node:crypto'
import {homedir} from 'node:os'
import {join, resolve} from 'node:path'
import {fileURLToPath} from 'node:url'

const source = fileURLToPath(new URL('.',import.meta.url))
const target = join(homedir(),'Library/Application Support/Insomnia Widget/relay')
const macFile = join(target,'mac.json')
const phoneFile = join(target,'phone.json')
const get = name => JSON.parse(readFileSync(name,'utf8'))
if (process.argv[2] === '--secrets') {
  console.log(JSON.stringify({MAC_TOKEN:get(macFile).token, PHONE_TOKEN:get(phoneFile).token}))
  process.exit(0)
}
if (!process.argv[2]) throw Error('Usage: node setup.mjs https://YOUR-WORKER.workers.dev [path/to/Insomnia.app]')
const url = new URL(process.argv[2])
if (url.protocol !== 'https:' || url.username || url.password || url.pathname !== '/' || url.search || url.hash)
  throw Error('Use the HTTPS Worker origin with no path')
const app = join(resolve(process.argv[3] || '/Applications/Insomnia.app'),'Contents/MacOS/Insomnia')
if (!existsSync(app)) throw Error('Insomnia is missing. Pass the installed Insomnia.app path.')
process.umask(0o077)
mkdirSync(target,{recursive:true})
for (const file of [macFile,phoneFile]) {
  if (existsSync(file) && get(file).origin !== url.origin) throw Error('This Mac is already configured for a different origin. Back up its relay folder first.')
}
const state = file => existsSync(file) ? get(file) : {origin:url.origin,token:randomBytes(40).toString('base64url')}
const mac = {...state(macFile),app}, phone = state(phoneFile)
writeFileSync(macFile,JSON.stringify(mac)+'\n',{mode:0o600})
writeFileSync(phoneFile,JSON.stringify(phone)+'\n',{mode:0o600})
cpSync(join(source,'mac-agent.mjs'),join(target,'mac-agent.mjs'))
cpSync(join(source,'../../scripts/insomnia-control'),join(target,'../insomnia-control'))
cpSync(join(source,'network-menu'),join(target,'network-menu'),{recursive:true})
mkdirSync(join(target,'instant-switch'),{recursive:true})
cpSync(join(source,'node_modules','ws'),join(target,'node_modules','ws'),{recursive:true})
const template = readFileSync(join(source,'Insomnia Timer.template.js'),'utf8')
const icons = Object.fromEntries(['open','closed'].map(k => [k,readFileSync(join(source,'eye-'+k+'.png')).toString('base64')]))
const widget = join(target,'Insomnia Timer Relay.js')
writeFileSync(widget,template.replace('/*SETTINGS*/',JSON.stringify(phone)).replace('/*ICONS*/',JSON.stringify(icons)),{mode:0o600})
const xml = str => str.replace(/[&<>"']/g,v=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&apos;'}[v]))
const label = 'com.insomnia.widget-relay'
const agents = join(homedir(),'Library/LaunchAgents')
mkdirSync(agents,{recursive:true})
const plist = join(agents,label+'.plist')
writeFileSync(plist,`<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>${label}</string>
<key>ProgramArguments</key><array><string>${xml(process.execPath)}</string><string>${xml(join(target,'mac-agent.mjs'))}</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/><key>ThrottleInterval</key><integer>10</integer>
<key>StandardOutPath</key><string>${xml(join(target,'agent.log'))}</string>
<key>StandardErrorPath</key><string>${xml(join(target,'agent-error.log'))}</string>
</dict></plist>
`,{mode:0o600})
console.log('Private iPhone script: '+widget)
console.log('LaunchAgent: '+plist)
