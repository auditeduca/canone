import {test} from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
import {startModuleHttpPilot} from '../gateway/p0-module-http-pilot.mjs';
import {moduleClient} from '../frontend/modules/client.mjs';
const load=p=>JSON.parse(readFileSync(new URL('../'+p,import.meta.url),'utf8'));
test('I02 real loopback HTTP and browser adapter dispatch all 26 modules',async()=>{
 const s=await startModuleHttpPilot({bank:load('content/cfc/p0_original_question_bank_v1.json'),registry:load('planning/s23/V10_MODULE_ENGINE_CONTRACTS_V1.json'),syntheticOnly:true});
 try{
 const api=moduleClient({getToken:()=>s.tokens['student-a'],fetchImpl:(p,o)=>fetch(s.url+p,o)});
 const rows=await api.catalog();assert.equal(rows.length,26);
 for(const m of rows){assert.equal(m.available,true);assert.notEqual(await api.execute(m.id),undefined,m.id)}
 const res=await fetch(s.url+'/api/pilot/modules/execute',{method:'POST',headers:{authorization:'Bearer '+s.tokens['student-a'],'content-type':'application/json'},body:JSON.stringify({id:'dashboard',userId:'student-b'})});assert.equal(res.status,400);
 const bad=await fetch(s.url+'/api/pilot/modules/catalog',{method:'POST',headers:{'content-type':'application/json'},body:'{}'});assert.equal(bad.status,401);
 const origin=await fetch(s.url+'/api/pilot/modules/catalog',{method:'POST',headers:{authorization:'Bearer '+s.tokens['student-a'],'content-type':'application/json',origin:'https://invalid.example'},body:'{}'});assert.equal(origin.status,403);
 }finally{await s.close()}
});
