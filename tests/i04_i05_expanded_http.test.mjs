import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {startModuleHttpPilot} from '../gateway/p0-module-http-pilot.mjs';
const load=p=>JSON.parse(readFileSync(new URL('../'+p,import.meta.url),'utf8'));
test('I04/I05 expanded 40-question HTTP journey and append-only editorial notes',async()=>{
 const bank=load('content/cfc/p0_original_question_bank_v2.json'),registry=load('planning/s23/V10_MODULE_ENGINE_CONTRACTS_V1.json');
 const s=await startModuleHttpPilot({bank,registry,syntheticOnly:true});
 const send=async(u,path,body)=>{const r=await fetch(s.url+'/api/pilot/'+path,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+s.tokens[u]},body:JSON.stringify(body)});return {status:r.status,...await r.json()}};
 const mod=async(u,id,input)=>send(u,'modules/execute',{id,...(input?{input}:{})});
 try{
 const q=await mod('student-a','reposicao');assert.equal(q.data.length,40);assert(!JSON.stringify(q.data).includes('gabarito'));
 const started=await mod('student-a','simulados',{action:'start'});assert.equal(started.status,200);const attemptId=started.data.id;
 const action=(a,x={})=>mod('student-a','simulados',{action:a,attemptId,...x});
 assert.notEqual((await action('reveal')).status,200);
 assert.notEqual((await mod('student-b','simulados',{action:'answer',attemptId,ordinal:1,option:'A'})).status,200);
 for(const q of bank.questoes)assert.equal((await action('answer',{ordinal:q.numero,option:q.gabarito})).status,200);
 assert.deepEqual((await action('finish')).data,{total:40,correct:40});
 assert.equal((await action('reveal')).data.length,40);
 assert.equal((await action('review',{ordinal:40})).status,200);
 assert.equal((await mod('student-a','dashboard')).data.correct,40);
 assert.equal((await send('student-a','editorial/queue',{})).status,403);
 const queue=await send('editor-a','editorial/queue',{});assert.equal(queue.data.length,40);
 const id=bank.questoes[0].id;
 for(const note of ['Primeira análise','Segunda análise'])assert.equal((await send('editor-a','editorial/note',{id,note})).status,200);
 const history=await send('editor-a','editorial/history',{id});assert.deepEqual(history.data.map(x=>x.revision),[1,2]);
 assert.equal((await send('editor-a','editorial/publish',{id})).status,404);
 assert.equal((await send('editor-a','editorial/queue',{})).data[0].state,'HOLD_EXPERT');
 }finally{await s.close()}
});
