import {createContentExperiences} from './p0-content-experiences.mjs';
import {accountingModule} from './p0-accounting-engine.mjs';
/** V09/V10: synthetic-only entitlement and module dispatch adapter. No billing or production Auth. */
export function createModulePilot({learning,registry,clock=()=>Date.now(),syntheticOnly=false}){
 if(syntheticOnly!==true||registry?.scope!=='SYNTHETIC_ONLY'||registry.production!=='NO_GO'||registry.modules?.length!==26)throw Error('REFUSE_NON_SYNTHETIC');
 const content=createContentExperiences({learning,clock});
 const allowed=new Set(['student-a','student-b']), grants=new Map(), receipts=new Map();
 const modules=new Map(registry.modules.map(m=>[m.id,Object.freeze({...m})]));
 if(modules.size!==26)throw Error('DUPLICATE_MODULE');
 const fail=code=>{throw Error(code)};
 const user=u=>{if(!allowed.has(u))fail('FORBIDDEN')};
 const operator=u=>{if(u!=='editor-a')fail('FORBIDDEN')};
 const valid=u=>{user(u);const g=grants.get(u);return !!g&&!g.revoked&&g.expiresAt>clock()};
 const dispatch=Object.freeze({simulados:'start','guia-de-bolso':'library','plano-de-estudos':'plan',reposicao:'catalog',glossario:'library','caderno-erros':'due',dashboard:'progress',flashcards:'flashcards',duelo:'duel','simulado-adaptativo':'adaptive',"contabilidade-ilustrada":"accounting:contabilidade-ilustrada","laboratorio":"accounting:laboratorio","calculadoras":"accounting:calculadoras","dre-interativa":"accounting:dre-interativa","balanco-3d":"accounting:balanco-3d","diario-e-razao":"accounting:diario-e-razao","matematica":"accounting:matematica","auditoria-pratica":"content:auditoria-pratica","pericia":"content:pericia","contabilidade-publica":"content:contabilidade-publica","casos":"content:casos","mapas-mentais":"content:mapas-mentais","cpc-visual":"content:cpc-visual","podcast":"content:podcast","videodulas":"content:videodulas","offline":"content:offline"});
 for(const [id,m] of modules){
  if(m.publication!=='NO_GO'||(m.state==='PILOT_ADAPTER'&&(!Object.hasOwn(dispatch,id)||m.operation!==dispatch[id]))||(m.state!=='PILOT_ADAPTER'&&(m.state!=='HOLD_IMPLEMENTATION'||m.operation!==null)))fail('INVALID_MODULE_CONTRACT');
 }
 return Object.freeze({
  grant(actor,u,receipt,expiresAt){operator(actor);user(u);
   if(typeof receipt!=='string'||!/^test-[a-z0-9-]{1,80}$/.test(receipt)||!Number.isSafeInteger(expiresAt)||expiresAt<=clock())fail('INVALID_SYNTHETIC_GRANT');
   const prev=receipts.get(receipt);if(prev){if(prev.user!==u||prev.expiresAt!==expiresAt)fail('RECEIPT_CONFLICT');return {replayed:true}}
   receipts.set(receipt,{user:u,expiresAt});grants.set(u,{expiresAt,revoked:false});return {replayed:false};
  },
  revoke(actor,u){operator(actor);user(u);const g=grants.get(u);if(g)g.revoked=true;return {revoked:true}},
  catalog(u){user(u);return [...modules.values()].map(m=>({id:m.id,engine:m.engine,state:m.state,available:m.state==='PILOT_ADAPTER'&&valid(u)}))},
  execute(u,id,input){user(u);if(!valid(u))fail('FEATURE_NOT_AUTHORIZED');const m=modules.get(id);if(!m)fail('NOT_FOUND');if(m.state!=='PILOT_ADAPTER')fail('MODULE_HOLD');if(id==='simulados'&&input!==undefined){if(!input||typeof input!=='object'||Array.isArray(input))fail('INVALID_INPUT');switch(input.action){case 'start':return learning.start(u);case 'answer':return learning.answer(u,input.attemptId,input.ordinal,input.option);case 'finish':return learning.finish(u,input.attemptId);case 'reveal':return learning.reveal(u,input.attemptId);case 'review':return learning.review(u,input.attemptId,input.ordinal);default:fail('INVALID_ACTION')}}return dispatch[id].startsWith('content:')?content.execute(u,id,input):dispatch[id].startsWith('accounting:')?accountingModule(id,input):learning[dispatch[id]](u,input)},
  publish(actor){operator(actor);fail('PUBLICATION_NO_GO')}
 });
}
