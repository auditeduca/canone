import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {createLearningPilot} from '../gateway/p0-original-learning-pilot.mjs';
import {createModulePilot} from '../gateway/p0-module-entitlements-pilot.mjs';
const load=p=>JSON.parse(readFileSync(new URL('../'+p,import.meta.url),'utf8'));
const bank=load('content/cfc/p0_original_question_bank_v1.json'),registry=load('planning/s23/V10_MODULE_ENGINE_CONTRACTS_V1.json');
function setup(){const learning=createLearningPilot({bank,syntheticOnly:true,clock:()=>0});const p=createModulePilot({learning,registry,syntheticOnly:true,clock:()=>0});p.grant('editor-a','student-a','test-a',100);return p}
test('M03 original cases hide answers until submission and isolate users',()=>{
 const p=setup();
 for(const [id,choice] of [['auditoria-pratica',0],['pericia',0],['contabilidade-publica',1],['casos',2]]){
  const c=p.execute('student-a',id);assert(!Object.hasOwn(c,'answer'));assert(!Object.hasOwn(c,'explanation'));
  assert.throws(()=>p.execute('student-a',id,{action:'answer',choice:99}),/INVALID_CHOICE/);
  assert.equal(p.execute('student-a',id,{action:'answer',choice}).correct,true);
  assert.throws(()=>p.execute('student-a',id,{action:'answer',choice}),/CASE_ALREADY_ANSWERED/);
  assert.throws(()=>p.execute('student-b',id),/FEATURE_NOT_AUTHORIZED/);
 }
 p.grant('editor-a','student-b','test-b',100);assert.equal(p.execute('student-b','casos',{action:'answer',choice:0}).correct,false);
});
test('M04 graph, original concepts, scripts and storyboard have explicit limits',()=>{
 const p=setup(),g=p.execute('student-a','mapas-mentais');
 assert(g.edges.every(e=>g.nodes.some(n=>n.id===e.from)&&g.nodes.some(n=>n.id===e.to)));
 assert.equal(p.execute('student-a','cpc-visual').normativeText,false);
 assert.equal(p.execute('student-a','podcast').audio,null);
 assert.equal(p.execute('student-a','videodulas').video,null);
});
test('M05 manifest integrity and revocation; no private download or sync',()=>{
 const p=setup(),m=p.execute('student-a','offline');const {sha256,downloadAllowed,...payload}=m;
 assert.equal(sha256,createHash('sha256').update(JSON.stringify(payload)).digest('hex'));
 assert.equal(downloadAllowed,false);assert.equal(m.scope,'MANIFEST_ONLY');
 assert.equal(p.catalog('student-a').filter(x=>x.available).length,26);
 p.revoke('editor-a','student-a');assert.throws(()=>p.execute('student-a','offline'),/FEATURE_NOT_AUTHORIZED/);
});
