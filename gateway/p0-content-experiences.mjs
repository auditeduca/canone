/** M03–M05: original synthetic practice cases and media preparation; no normative text or offline publication. */
import {createHash} from 'node:crypto';
const cases=Object.freeze({
 'auditoria-pratica':{title:'Conciliação de recebíveis',facts:'Razão: R$ 10.000; confirmação: R$ 9.200. Não há explicação documentada para a diferença.',choices:['Investigar a diferença e obter evidência','Ajustar sem suporte','Ignorar a diferença'],answer:0,explanation:'Uma divergência exige investigação e evidência; não determina isoladamente um ajuste.'},
 pericia:{title:'Reconciliação de pagamentos',facts:'Contrato fictício: R$ 12.000; comprovantes: R$ 8.000 e R$ 3.000.',choices:['R$ 1.000 não conciliado','R$ 4.000 não conciliado','R$ 12.000 não conciliado'],answer:0,explanation:'12.000 − 8.000 − 3.000 = 1.000. A diferença não é por si só conclusão pericial.'},
 'contabilidade-publica':{title:'Controle de execução fictício',facts:'Dotação hipotética: R$ 50.000; empenhos informados: R$ 32.000; sem outras alterações.',choices:['R$ 82.000','R$ 18.000','R$ 32.000'],answer:1,explanation:'Saldo aritmético da dotação: 50.000 − 32.000. Não representa certificação normativa.'},
 casos:{title:'Apuração simplificada de margem',facts:'Receitas: R$ 20.000; custos: R$ 12.000; despesas: R$ 3.000.',choices:['R$ 8.000','R$ 17.000','R$ 5.000'],answer:2,explanation:'Resultado simplificado: 20.000 − 12.000 − 3.000.'}
});
const fail=c=>{throw Error(c)};
const graph={nodes:[{id:'pl',label:'Patrimônio líquido'},{id:'ativo',label:'Ativo'},{id:'passivo',label:'Passivo'},{id:'resultado',label:'Resultado'}],edges:[{from:'ativo',to:'pl',relation:'compõe equação'},{from:'passivo',to:'pl',relation:'compõe equação'},{from:'resultado',to:'pl',relation:'pode alterar'}]};
const concepts=[{id:'equacao',title:'Equação patrimonial',summary:'Ativo menos passivo corresponde ao patrimônio líquido.',review:'HOLD_EXPERT'},{id:'depreciacao',title:'Depreciação linear',summary:'Distribuição da base depreciável pela vida útil estimada em parcelas lineares.',review:'HOLD_EXPERT'}];
const sha=s=>createHash('sha256').update(s).digest('hex');
export function createContentExperiences({learning,clock=()=>Date.now()}){
 const attempts=new Map();
 const check=u=>{if(!['student-a','student-b'].includes(u))fail('FORBIDDEN')};
 return {execute(u,id,input={}){
  check(u);if(!input||typeof input!=='object'||Array.isArray(input))fail('INVALID_INPUT');
  if(Object.hasOwn(cases,id)){
   const c=cases[id],key=u+'|'+id,action=input.action??'open';
   if(action==='open'){const {answer,explanation,...safe}=c;return {...structuredClone(safe),scope:'SYNTHETIC_ONLY'}}
   if(action==='answer'){if(!Number.isInteger(input.choice)||input.choice<0||input.choice>=c.choices.length)fail('INVALID_CHOICE');if(attempts.has(key))fail('CASE_ALREADY_ANSWERED');const result={correct:input.choice===c.answer,explanation:c.explanation};attempts.set(key,result);return {...result}}
   fail('INVALID_ACTION');
  }
  switch(id){
   case 'mapas-mentais':return structuredClone(graph);
   case 'cpc-visual':return {concepts:structuredClone(concepts),normativeText:false,normativeVersion:null,publication:'NO_GO'};
   case 'podcast':return {title:'Equação patrimonial em três minutos',format:'SCRIPT_ONLY',transcript:'O ativo representa recursos; o passivo, obrigações. O patrimônio líquido é a diferença entre ambos. Em um exercício com ativo de cem e passivo de quarenta, o patrimônio líquido é sessenta.',audio:null,review:'HOLD_EXPERT'};
   case 'videodulas':return {title:'Exemplo de depreciação linear',format:'STORYBOARD_ONLY',frames:[{caption:'Custo de 10.000 e residual de 2.000.'},{caption:'Base depreciável de 8.000.'},{caption:'Em quatro anos, 2.000 por ano.'}],video:null,review:'HOLD_EXPERT'};
   case 'offline':{
    // Only a manifest preview: no actual private data, service worker, device persistence or sync.
    const items=learning.library(u).map(x=>({id:x.id,title:x.title}));
    const payload={version:1,items,expiresAt:clock()+3600000,scope:'MANIFEST_ONLY',publication:'NO_GO'};
    return {...payload,sha256:sha(JSON.stringify(payload)),downloadAllowed:false};
   }
   default:fail('UNKNOWN_CONTENT_MODULE');
  }
 }};
}
