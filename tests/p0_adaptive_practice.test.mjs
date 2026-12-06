import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createLearningPilot} from '../gateway/p0-original-learning-pilot.mjs';
import {createModulePilot} from '../gateway/p0-module-entitlements-pilot.mjs';
import {ledger} from '../gateway/p0-accounting-engine.mjs';
const load=p=>JSON.parse(readFileSync(new URL('../'+p,import.meta.url),'utf8'));
const bank=load('content/cfc/p0_original_question_bank_v1.json'),registry=load('planning/s23/V10_MODULE_ENGINE_CONTRACTS_V1.json');
test('M01 zero balances are canonical positive zero',()=>{const x=ledger([]);assert.equal(x.balance.liabilities,0);assert.equal(x.dre.revenue,0)});
test('M02 flashcards and adaptive selection reuse own reviews and errors',()=>{
 let now=0;const p=createLearningPilot({bank,syntheticOnly:true,clock:()=>now});
 const id=p.start('student-a').id;
 for(const q of bank.questoes)p.answer('student-a',id,q.numero,q.numero===20?'A':q.gabarito);
 p.finish('student-a',id);p.review('student-a',id,20);now=86400000;
 assert.equal(p.flashcards('student-a').length,1);assert.equal(p.flashcards('student-b').length,0);
 assert.equal(p.adaptive('student-a')[0].objectiveId,bank.questoes[19].objective_id);
 assert.equal(p.adaptive('student-b')[0].ordinal,1);
 assert(!JSON.stringify(p.flashcards('student-a')).includes('gabarito'));
});
test('M02 duel two distinct students, locked answers, no early result and entitlement checks',()=>{
 const p=createLearningPilot({bank,syntheticOnly:true,clock:()=>0});
 const m=createModulePilot({learning:p,registry,syntheticOnly:true,clock:()=>0});
 m.grant('editor-a','student-a','test-a',100);m.grant('editor-a','student-b','test-b',100);
 const d=m.execute('student-a','duelo');
 assert.throws(()=>m.execute('student-b','duelo',{action:'result',id:d.id}),/OBJECT_NOT_FOUND/);
 m.execute('student-b','duelo',{action:'join',id:d.id});
 assert.throws(()=>m.execute('student-a','duelo',{action:'result',id:d.id}),/DUEL_NOT_FINISHED/);
 for(const q of bank.questoes.slice(0,5)){m.execute('student-a','duelo',{action:'answer',id:d.id,ordinal:q.numero,option:q.gabarito});m.execute('student-b','duelo',{action:'answer',id:d.id,ordinal:q.numero,option:q.gabarito})}
 assert.deepEqual(m.execute('student-a','duelo',{action:'result',id:d.id}).scores,[{self:true,correct:5},{self:false,correct:5}]);
 assert.throws(()=>m.execute('student-a','duelo',{action:'answer',id:d.id,ordinal:1,option:'A'}),/DUEL_NOT_ACTIVE/);
 m.revoke('editor-a','student-b');assert.throws(()=>m.execute('student-b','duelo',{action:'result',id:d.id}),/FEATURE_NOT_AUTHORIZED/);
});
