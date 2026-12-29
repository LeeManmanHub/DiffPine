// 本地扫描所有可达提交、提交说明、路径、唯一文件对象和当前工作区。永不输出命中内容。@author liy
import {execFileSync} from 'node:child_process'
import {readFileSync, lstatSync, existsSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'

const root = fileURLToPath(new URL('../',import.meta.url))
const git = (...args) => execFileSync('git',args,{cwd:root,windowsHide:true,maxBuffer:96*1024*1024})
const lines = (...args) => git(...args).toString().trimEnd().split('\n').filter(Boolean)
const commits = lines('rev-list','--all')
const identities = new Set()
const files = new Map()
const flags = new Map()
const rules = {
  secret: /-----BEGIN (?:[A-Z ]+ )?PRIVATE KEY-----|(?:gh[pousr]_|github_pat_)[\w]{30,}|(?:AKIA|ASIA)[A-Z0-9]{16}|(?:sk-|xox[baprs]-)[\w-]{24,}|https?:\/\/[^/\s:@]+:[^/\s@]+@/i,
  assigned: /\b(?:password|api[_-]?key|secret|access[_-]?token)\b\s*[:=]\s*["'][^"'\r\n]{10,}["']/i,
  workstation: /(?:[C-Z]:[\\/]+(?:users|work|localcodex|devcache)[\\/]+|\/(?:Users|home)\/[a-z0-9_-]+\/)/i,
  internal: /\b(?:10\.\d+|192\.168|172\.(?:1[6-9]|2\d|3[01]))\.\d+\.\d+\b/i,
  email: /[\w.+-]+@(?!example\.(?:com|org|invalid)|users\.noreply\.github\.com)[\w.-]+\.[a-z]{2,}/i,
  privateFile: /(?:^|\/)(?:\.env(?:\..*)?|id_rsa|credentials\.json|[^/]+\.(?:pfx|keystore|p12|pem|key|sql|dump))$/i
}
const flag = (kind,source) => {
  if(!flags.has(kind)){flags.set(kind,new Set())}
  flags.get(kind).add(source)
}
const terms=(process.env.DIFFPINE_AUDIT_TERMS||'').toLowerCase().split('|').filter(Boolean)
function inspect(text,source){
  if(terms.some(t=>text.toLowerCase().includes(t))){flag('custom',source)}
  for(const [key,pattern] of Object.entries(rules)){
    if(pattern.test(text)){flag(key,source)}
  }
}
for(const id of commits){
  const [author,committer,...body]=git('show','-s','--format=%ae%n%ce%n%B',id).toString().split('\n')
  for(const mail of [author,committer]){
    if(mail&&!mail.endsWith('@users.noreply.github.com')){identities.add(mail);flag('identity',id)}
  }
  inspect(body.join('\n'),'message:'+id)
  for(const item of git('ls-tree','-rz',id).toString().split('\0')){
    if(!item){continue}
    const end=item.indexOf('\t')
    const [,type,oid]=item.slice(0,end).split(' ')
    const path=item.slice(end+1)
    inspect(path,'path:'+path)
    if(type!=='blob'){flag('nonBlob',oid);continue}
    if(!files.has(oid)){files.set(oid,path)}
  }
}
// 批量读取避免每个历史版本都启动 git 子进程。按字节长度切分，禁止把二进制当文本。
const raw=execFileSync('git',['cat-file','--batch'],{cwd:root,windowsHide:true,input:[...files.keys()].join('\n')+'\n',maxBuffer:192*1024*1024})
let offset=0
for(const oid of files.keys()){
  const end=raw.indexOf(10,offset)
  const [found,type,size]=raw.toString('ascii',offset,end).split(' ')
  if(oid!==found||type!=='blob'||!Number.isInteger(+size)){throw Error('Incomplete Git object')}
  const buf=raw.subarray(end+1,end+1+Number(size))
  if(buf.includes(0)){flag('binary','blob:'+oid)} else {inspect(buf.toString(),'blob:'+oid)}
  offset=end+2+buf.length
}
let working=0
for(const file of git('ls-files','-z','--cached','--others','--exclude-standard').toString().split('\0')){
  if(!file){continue}
  const path=resolve(root,file)
  if(!existsSync(path)||!lstatSync(path).isFile()){continue}
  working++
  const buf=readFileSync(path)
  inspect(file,'path:'+file)
  if(buf.includes(0)){flag('binary','work:'+file)}else{inspect(buf.toString(),'work:'+file)}
}
const findings=Object.fromEntries([...flags].map(([kind,items])=>[kind,items.size]))
console.log(JSON.stringify({head:git('rev-parse','--short','HEAD').toString().trim(),commits:commits.length,blobs:files.size,working,nonAnonymousIdentities:identities.size,findings},null,2))
if(process.argv.includes('--locate')){
  for(const [kind,items] of flags){
    if(kind==='identity'){continue}
    for(const item of items){
      const ref=item.startsWith('blob:')?item.slice(5,15):'local'
      console.log(kind,ref,item.startsWith('blob:')?files.get(item.slice(5)):item)
    }
  }
}
if(process.argv.includes('--strict')&&flags.size){process.exitCode=1}
