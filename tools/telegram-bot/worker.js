// Cheip OS Telegram bot (Cloudflare Worker). Texts: tools/telegram-bot/answers.json
// Devices, ports and news are read live from GitHub, so the bot is always up to date.
const G="cheipstudio-cmyk/cheip-os",R="https://raw.githubusercontent.com/"+G+"/main/",API="https://api.github.com/repos/"+G+"/";
const get=async(u,j=1)=>{const r=await fetch(u,{headers:{"User-Agent":"cheip-bot"},cf:{cacheTtl:600,cacheEverything:true}});return j?r.json():r.text()};
const tg=(e,m,b)=>fetch("https://api.telegram.org/bot"+e.BOT_TOKEN+"/"+m,{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify(b)});
const esc=s=>String(s).replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;");
const last=new Map();
async function sec(t){const h=await crypto.subtle.digest("SHA-256",new TextEncoder().encode("cheip:"+t));return[...new Uint8Array(h)].map(b=>b.toString(16).padStart(2,"0")).join("").slice(0,40)}
async function ports(){
  let s="",L={ready:"✅ ready",testing:"🧪 testing"}
  try{for(const d of (await get("https://cheipstudio-cmyk.github.io/cheip-os/ports.json")).devices)s+="<b>"+esc(d.name)+"</b>: "+(L[d.status]||"🔧 in progress")+(d.maintainer?" by "+esc(d.maintainer):"")+"\n"}catch(e){}
  try{const p=(await get(API+"pulls?state=open&per_page=50")).filter(p=>/^devices?:/i.test(p.title)||p.labels.some(l=>l.name=="device"))
    if(p.length){s+="\n<b>Pull requests open now</b>\n"
      for(const x of p)s+="🔧 <a href=\""+x.html_url+"\">"+esc(x.title)+"</a> by "+esc(x.user.login)+"\n"}}catch(e){}
  try{const i=(await get(API+"issues?state=open&labels="+encodeURIComponent("port: in progress")+"&per_page=50")).filter(x=>!x.pull_request)
    if(i.length){s+="\n<b>Ports announced</b>\n"
      for(const x of i)s+="• <a href=\""+x.html_url+"\">"+esc(x.title)+"</a> ("+esc((x.assignee||x.user).login)+")\n"}}catch(e){}
  return s}
async function devices(A){return A.devices_intro+"\n\n"+await ports()+"\n"+A.devices_outro}
async function news(v){
  const c=await get(R+"CHANGELOG.md",0),parts=c.split(/^## /m).slice(1)
  const p=(v&&parts.find(x=>x.startsWith(v)))||parts[0]
  if(!p)return""
  const [h,...b]=p.split("\n")
  return("🆕 <b>Cheip OS "+esc(h.trim())+"</b>\n\n"+esc(b.join("\n").trim().slice(0,2500)).replace(/^- /gm,"• "))+"\n\n<b>Devices and ports</b>\n"+await ports()}
const RULES=[["news",/\b(news|new|novit|changelog|what'?s new|cosa c'è di nuovo)|\b0\.\d+\.\d+/i],
 ["devices",/\b(samsung|galaxy|xiaomi|redmi|poco|realme|oppo|huawei|motorola|moto|lg|nokia|oneplus|pixel|htc|sony|lenovo|tablet|lumia|device|port|support|rom|dispositiv|quando)\b/i],
 ["install",/\b(install|flash|installer|download)/i],["android",/\b(android|waydroid|whatsapp|apk|play store)/i],["status",/\b(calls?|sms|mobile data|4g|camera|modem|chiamat)/i]];
export default{async fetch(q,e){
  const u=new URL(q.url);if(!e.BOT_TOKEN)return new Response("BOT_TOKEN missing");const S=await sec(e.BOT_TOKEN);
  if(u.pathname=="/setup"){const r=await tg(e,"setWebhook",{url:u.origin+"/hook",secret_token:S,allowed_updates:["message"]});
    await tg(e,"setMyCommands",{commands:["help","devices","news","install","port","android","status","links","support"].map(c=>({command:c,description:c}))});
    return new Response((await r.json()).ok?"Bot ready":"Setup failed")}
  if(u.pathname!="/hook"||q.headers.get("X-Telegram-Bot-Api-Secret-Token")!=S)return new Response("Cheip OS bot");
  const m=(await q.json().catch(()=>({}))).message;if(!m)return new Response("ok");
  const A=await get(R+"tools/telegram-bot/answers.json");
  const say=t=>t&&tg(e,"sendMessage",{chat_id:m.chat.id,text:t,parse_mode:"HTML",reply_to_message_id:m.message_id,disable_web_page_preview:true});
  const ans=async(k,t)=>k=="devices"?devices(A):k=="news"?news((t.match(/\d+\.\d+\.\d+/)||[])[0]):A[k];
  if(m.new_chat_members){const n=m.new_chat_members.filter(x=>!x.is_bot).map(x=>esc(x.first_name)).join(", ");if(n)await say(A.welcome.replace("{name}",n));return new Response("ok")}
  const t=(m.text||m.caption||"").trim(),c=t.match(/^\/([a-z]+)/i);
  if(c){const k=c[1].toLowerCase()=="start"?"help":c[1].toLowerCase();if(A[k]||k=="devices"||k=="news")await say(await ans(k,t));return new Response("ok")}
  if(!(t.includes("?")||/^(when|how|can|will|does|any|what|quando|come|cosa|novit)/i.test(t))||t.length<6)return new Response("ok");
  for(const[k,re]of RULES)if(re.test(t)){const id=m.chat.id+k;if(Date.now()-(last.get(id)||0)<9e5)break;last.set(id,Date.now());await say(await ans(k,t));break}
  return new Response("ok")}};
