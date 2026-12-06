/** V03–V08 original-content pilot, server-side in-memory only. Never a production Auth or publication path. */
import {randomUUID} from 'node:crypto';
export function createLearningPilot({bank,clock=()=>Date.now(),syntheticOnly=false}){
 if(syntheticOnly!==true||bank?.scope!=='synthetic_ci'||bank?.publication!=='NO_GO'||![20,40].includes(bank.questoes?.length))throw Error('REFUSE_NON_SYNTHETIC');
 const questions=structuredClone(bank.questoes), attempts=new Map(), reviews=new Map(), editorial=new Map();
 const duels=new Map();
 const users=new Set(['student-a','student-b']), admins=new Set(['editor-a']);
 const err=code=>{throw Error(code)};
 const student=u=>{if(!users.has(u))err('FORBIDDEN')};
 const editor=u=>{if(!admins.has(u))err('FORBIDDEN')};
 const q=n=>questions.find(x=>x.numero===n)||err('INVALID_QUESTION');
 const get=(u,id)=>{student(u);const a=attempts.get(id);if(!a||a.user!==u)err('OBJECT_NOT_FOUND');return a};
 const publicQuestion=x=>({ordinal:x.numero,objectiveId:x.objective_id,prompt:x.enunciado,choices:{...x.alternativas}});
 const result=a=>({total:questions.length,correct:questions.filter(x=>a.answers.get(x.numero)===x.gabarito).length});
 return {
  catalog(u){student(u);return questions.map(publicQuestion)},
  start(u){student(u);const id=randomUUID();attempts.set(id,{user:u,answers:new Map(),closed:false});return {id}},
  answer(u,id,n,option){const a=get(u,id),x=q(n);if(a.closed)err('ATTEMPT_CLOSED');if(!Object.hasOwn(x.alternativas,option))err('INVALID_OPTION');a.answers.set(n,option);return {accepted:true}},
  finish(u,id){const a=get(u,id);if(a.answers.size!==questions.length)err('INCOMPLETE_ATTEMPT');a.closed=true;return result(a)},
  reveal(u,id){const a=get(u,id);if(!a.closed)err('REVEAL_BEFORE_FINISH');return questions.map(x=>({ordinal:x.numero,selected:a.answers.get(x.numero),correct:x.gabarito,explanation:x.explicacao}))},
  review(u,id,n){const a=get(u,id),x=q(n);if(!a.closed)err('REVIEW_BEFORE_FINISH');const k=u+'|'+id+'|'+n;if(!reviews.has(k)){const correct=a.answers.get(n)===x.gabarito;reviews.set(k,{id:randomUUID(),user:u,ordinal:n,objectiveId:x.objective_id,correct,dueAt:clock()+(correct?3:1)*86400000})}const {user,...row}=reviews.get(k);return {...row}},
  due(u){student(u);return [...reviews.values()].filter(x=>x.user===u&&x.dueAt<=clock()).map(({user,...x})=>({...x}))},
  progress(u){student(u);const a=[...attempts.values()].filter(x=>x.user===u&&x.closed);return {attempts:a.length,answered:a.length*questions.length,correct:a.reduce((s,x)=>s+result(x).correct,0),reviews:[...reviews.values()].filter(x=>x.user===u).length}},
  plan(u){student(u);const counts=new Map();for(const a of attempts.values())if(a.user===u&&a.closed)for(const x of questions)if(a.answers.get(x.numero)!==x.gabarito)counts.set(x.objective_id,(counts.get(x.objective_id)||0)+1);return [...counts].sort((a,b)=>b[1]-a[1]||a[0].localeCompare(b[0])).map(([objectiveId,misses])=>({objectiveId,misses,action:'REVISAR_E_PRATICAR'}))},
  flashcards(u){student(u);return [...reviews.values()].filter(x=>x.user===u&&x.dueAt<=clock()).map(x=>({reviewId:x.id,ordinal:x.ordinal,front:q(x.ordinal).enunciado,choices:{...q(x.ordinal).alternativas}}))},
  adaptive(u){student(u);const misses=new Map();for(const a of attempts.values())if(a.user===u&&a.closed)for(const x of questions)if(a.answers.get(x.numero)!==x.gabarito)misses.set(x.objective_id,(misses.get(x.objective_id)||0)+1);
   return [...questions].sort((a,b)=>(misses.get(b.objective_id)||0)-(misses.get(a.objective_id)||0)||a.numero-b.numero).slice(0,5).map(publicQuestion)},
  duel(u,input={}){student(u);const action=input?.action??'create';
   if(action==='create'){const id=randomUUID();duels.set(id,{members:[u],answers:new Map(),closed:false});return {id,questions:questions.slice(0,5).map(publicQuestion)}}
   const d=duels.get(input.id);if(!d)err('OBJECT_NOT_FOUND');
   if(action==='join'){if(d.closed||d.members.includes(u)||d.members.length!==1)err('DUEL_JOIN_DENIED');d.members.push(u);return {id:input.id,questions:questions.slice(0,5).map(publicQuestion)}}
   if(!d.members.includes(u))err('OBJECT_NOT_FOUND');
   if(action==='answer'){if(d.closed||d.members.length!==2)err('DUEL_NOT_ACTIVE');if(!Number.isInteger(input.ordinal)||input.ordinal<1||input.ordinal>5||!Object.hasOwn(q(input.ordinal).alternativas,input.option))err('INVALID_OPTION');
    if(!d.answers.has(u))d.answers.set(u,new Map());const own=d.answers.get(u);if(own.has(input.ordinal))err('DUEL_ANSWER_LOCKED');own.set(input.ordinal,input.option);
    d.closed=d.members.every(m=>d.answers.get(m)?.size===5);return {accepted:true,closed:d.closed}}
   if(action==='result'){if(!d.closed)err('DUEL_NOT_FINISHED');return {scores:d.members.map(m=>({self:m===u,correct:[...d.answers.get(m)].filter(([n,o])=>q(n).gabarito===o).length}))}}
   err('INVALID_DUEL_ACTION');
  },
  library(u){student(u);return [{id:'equacao-patrimonial',title:'Equação patrimonial',summary:'Ativo = passivo + patrimônio líquido.',status:'HOLD_EXPERT'},{id:'resultado',title:'Resultado do período',summary:'Em um exercício simplificado, receitas menos despesas determinam o resultado.',status:'HOLD_EXPERT'},{id:'depreciacao-linear',title:'Depreciação linear',summary:'Base depreciável dividida pela vida útil estimada.',status:'HOLD_EXPERT'}]},
  editorialQueue(u){editor(u);return questions.map(x=>({id:x.id,objectiveId:x.objective_id,state:'HOLD_EXPERT',revision:editorial.get(x.id)?.length??0}))},
  editorialHistory(u,id){editor(u);if(!questions.some(x=>x.id===id))err('OBJECT_NOT_FOUND');return structuredClone(editorial.get(id)??[])},
  editorialNote(u,id,note){editor(u);if(!questions.some(x=>x.id===id)||typeof note!=='string'||!note.trim()||note.length>1000)err('INVALID_NOTE');const history=editorial.get(id)??[];history.push({revision:history.length+1,actor:u,note:note.trim(),at:clock()});editorial.set(id,history);return {state:'HOLD_EXPERT'}},
  publish(u){editor(u);err('PUBLICATION_NO_GO')}
 };
}
