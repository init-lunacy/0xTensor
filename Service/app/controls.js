// Local preferences belong to this browser origin. Web tools never receive this payload.
const memoryKey='swift-local-memory-v2';
const mode=$('#mode');
const memoryPanel=$('#memory');
const descriptions={
  local:'',
  web:'Exa receives a query based on this message or its public links. Files and history stay local.',
  deep:'Exa receives several queries and page URLs. 0xTensor checks passages locally. Keep private details out of your question.',
  browser:'Paste one public HTTPS link. A fresh browser session can open tabs within the page, expand sections and follow same-site links. No sign-ins or form submissions.'
};
function setMode(value) {
  mode.value=value;
  $('#mode-name').textContent=mode.selectedOptions[0].textContent;
  $('#mode-box').classList.toggle('enabled',value!=='local');
  $('#webinfo').textContent=descriptions[value];
  $('#webinfo').hidden=value==='local';
  if (!document.body.classList.contains('empty')) requestAnimationFrame(()=>scrollToLatest());
}
mode.addEventListener('change',()=>setMode(mode.value));
function readMemory(){
  let data;
  try{data=JSON.parse(storageGet(memoryKey)||'{}')}catch{}
  return {enabled:data?.enabled!==false,recall:data?.recall!==false,notes:Array.isArray(data?.notes)?data.notes.filter(n=>typeof n==='string').slice(-32):[]};
}
function writeMemory(data){
  const ok=storageSet(memoryKey,JSON.stringify(data));
  renderMemory();
  $('#memory-status').textContent=ok?'Saved in this browser.':'Storage is full. Free space in this browser before saving.';
  return ok;
}
function renderMemory(){
  const m=readMemory();
  $('#memory-badge').textContent=m.enabled?(m.notes.length||'On'):'Paused';
  $('#remember').checked=m.enabled;
  $('#recall').checked=m.recall;
  $('#recall').disabled=!m.enabled;
  const list=$('#memory-list');
  list.replaceChildren();
  if(!m.notes.length)list.textContent='No saved notes yet.';
  for(const note of m.notes){
    const li=document.createElement('li');
    const name=document.createElement('span');
    name.textContent=note;
    const edit=document.createElement('button');edit.textContent='Edit';
    edit.onclick=()=>{
      const v=prompt('Edit saved note',note);
      if(!v?.trim())return;
      if(v.length>400){$('#memory-status').textContent='Keep notes under 401 characters.';return;}
      const fresh=readMemory();
      fresh.notes=[...new Set(fresh.notes.map(x=>x===note?v.trim():x))];
      writeMemory(fresh);
    };
    const remove=document.createElement('button');remove.textContent='Delete';
    remove.onclick=()=>{
      const fresh=readMemory();
      fresh.notes=fresh.notes.filter(x=>x!==note);
      writeMemory(fresh);
    };
    li.append(name,edit,remove);list.append(li);
  }
}
function saveNote(note){
  const m=readMemory();
  if(!note||note.length>400||m.notes.length>=32&&!m.notes.includes(note))return false;
  m.notes=[...new Set([...m.notes,note])];
  return writeMemory(m);
}
function noteRequest(text) {
  // Never extract notes from quoted examples, tool output, model answers or attachments.
  const match=text.trim().match(/^(?:please\s+)?remember (?:that |this:\s*)([^\n]{3,400})$/i);
  if(!match||/[?"“”\x60]|https?:|(?:password|token|passcode|api.?key|secret|credit card|private key|recovery phrase)\b|\d{9,}/i.test(match[1]))return '';
  return match[1].trim();
}
function recallData() {
  const m=readMemory();
  if(!m.enabled)return {};
  const recent=[];
  if(m.recall&&mode.value==='local') {
    for(const conv of conversations) {
      if(conv.id===activeId)continue;
      for(let i=conv.messages.length-2;i>=0 && recent.length<200;i-=2){
        const user=userParts(conv.messages[i].content).text;
        const answer=String(conv.messages[i+1]?.content||'');
        if(/(?:password|passcode|api.?key|secret|private key|access.?token|bearer |recovery phrase|\d{9,}|[\w+-]+@[\w.-]+\.[a-z]{2,}|[A-Za-z0-9_-]{32,})/i.test(user+' '+answer))continue;
        if(!user||/^((please )?remember |forget )/i.test(user.trim())||/password|api.?key|passcode|secret|private key/i.test(user))continue;
        recent.push({text:'Earlier question: '+user.slice(0,520)+'\nEarlier assistant answer (may be incorrect): '+answer.slice(0,590)});
      }
    }
  }
  return {notes:m.notes,recent};
}
function openMemory(){
  $('#memory-status').textContent='';renderMemory();memoryPanel.showModal();
}
$('#memory-open').onclick=openMemory;
$('#memory-close').onclick=()=>memoryPanel.close();
$('#remember').onchange=e=>writeMemory({...readMemory(),enabled:e.target.checked});
$('#recall').onchange=e=>writeMemory({...readMemory(),recall:e.target.checked});
$('#memory-form').onsubmit=e=>{
  e.preventDefault();
  const input=$('#memory-note');
  if(saveNote(input.value.trim()))input.value='';
  else $('#memory-status').textContent='Could not save. Use up to 32 notes, each 1–400 characters.';
};
window.addEventListener('storage',e=>{
  if(e.key===memoryKey)renderMemory();
  if(e.key===storeKey&&!controller){conversations=load();renderRecents();}
});
renderMemory();
function showActivity(box,message){
  const actions=box.querySelector('.actions');
  const expanded=actions.querySelector('details')?.open;
  actions.replaceChildren();
  if(message.route){
    const route=document.createElement('span');
    route.textContent=(message.adaptive?'Auto · ':'Thinking · ')+(message.route==='none'?'Off':effortTitle(message.route));
    actions.append(route);
  }
  const remember=message.recall;
  if(remember||message.saved){
    const b=document.createElement('button');b.type='button';b.onclick=openMemory;
    const labels=[];
    if(remember?.notes)labels.push(remember.notes+' saved note'+(remember.notes===1?'':'s'));
    if(remember?.snippets)labels.push(remember.snippets+' past turn'+(remember.snippets===1?'':'s'));
    if(message.saved)labels.push(message.saved);
    b.textContent=labels.join(' · ');actions.append(b);
  }
  const events=message.activities||[];
  if(events.length){
    const panel=document.createElement('details');panel.open=!!expanded;
    const title=document.createElement('summary');
    title.textContent=events.at(-1);
    const ol=document.createElement('ol');
    for(const line of events){const li=document.createElement('li');li.textContent=line;ol.append(li);}
    panel.append(title,ol);
    if(message.audit?.matched_passages){
      const strong=document.createElement('strong');
      strong.textContent='Claim checked locally';
      const claim=document.createElement('p');claim.textContent=message.audit.claim;
      panel.append(strong,claim);
      for(const item of message.audit.matched_passages){
        try{
          const u=new URL(item.url);
          if(!['http:','https:'].includes(u.protocol))continue;
          const source=document.createElement('a');source.href=u.href;source.textContent=u.hostname;source.target='_blank';source.rel='noreferrer noopener';
          const q=document.createElement('blockquote');q.textContent=item.quote;
          panel.append(source,q);
        }catch{}
      }
    }
    actions.append(panel);
  }
}
