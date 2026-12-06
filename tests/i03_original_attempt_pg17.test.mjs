import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {readFileSync} from 'node:fs';
const env=process.env;
if(env.GITHUB_ACTIONS!=='true'||env.CANONE_CI_PG17_ONLY!=='yes'||env.CANONE_SYNTHETIC_TEST_ONLY!=='1'||!/^[a-f0-9]{12,64}$/.test(env.CANONE_CI_PG17_CONTAINER??'')||!/^\d{4,5}$/.test(env.CANONE_CI_PG17_PORT??'')||['DATABASE_URL','SUPABASE_DB_URL','SUPABASE_DB_PASSWORD','SUPABASE_SERVICE_ROLE_KEY','CANONE_PG_DSN','CANONE_SUPABASE_URL'].some(k=>env[k]))throw Error('REFUSE_NON_EPHEMERAL');
const require=createRequire(new URL('../source-s22/backend/package.json',import.meta.url));
const {Pool}=require('pg');
const cfg={host:'127.0.0.1',port:Number(env.CANONE_CI_PG17_PORT),database:'canone_i03_ci',ssl:false,user:'postgres',password:'synthetic_ci_only_not_real',max:1};
const bank=JSON.parse(readFileSync(new URL('../content/cfc/p0_original_question_bank_v1.json',import.meta.url),'utf8'));
test('I03 imported draft corpus survives pool restart with exact answer lineage',async()=>{
 let pool=new Pool(cfg);
 try{
 const a=await pool.query("SELECT form_id FROM canone_intake_ci.import_receipt WHERE source_key='p0-original-v1'");
 assert.equal(a.rowCount,1);const id=a.rows[0].form_id;
 await pool.end();pool=new Pool(cfg);
 const rows=await pool.query("SELECT fi.ordinal,e.correct_option,c.state FROM canone_learning.exam_form_item fi JOIN canone_learning.answer_key k ON k.exam_form_id=fi.exam_form_id JOIN canone_learning.answer_key_entry e ON e.answer_key_id=k.id AND e.ordinal=fi.ordinal JOIN canone_learning.item i ON i.id=fi.item_id JOIN canone_editorial.content_item c ON c.id=i.content_item_id WHERE fi.exam_form_id=$1 AND k.status='preliminar' ORDER BY fi.ordinal",[id]);
 assert.equal(rows.rowCount,20);
 assert.deepEqual(rows.rows.map(x=>x.correct_option),bank.questoes.map(x=>x.gabarito));
 assert(rows.rows.every(x=>x.state==='rascunho'));
 const b=await pool.query("SELECT count(*)::int AS n FROM canone_intake_ci.import_receipt WHERE form_id=$1",[id]);assert.equal(b.rows[0].n,1);
 const acl=await pool.query("SELECT has_schema_privilege('authenticated','canone_intake_ci','USAGE') AS exposed");assert.equal(acl.rows[0].exposed,false);
 }finally{await pool.end()}
});

import {createGateway,makePgExecutor,makeSupabaseAuthVerifier} from '../gateway/alpha12-core.mjs';
import {makeServer} from '../gateway/alpha9-server.mjs';
import {syntheticAuthFetch,syntheticToken} from './fixtures/ns02-local-auth.mjs';
test('I03 B-D: persisted attempts, review receipts and progress survive gateway recreation',async()=>{
 const A='11111111-1111-4111-8111-111111111111';
 const B='22222222-2222-4222-8222-222222222222';
 // Use the already sealed two-item synthetic fixture, NOT the unapproved original corpus.
 const form='00000000-0000-4000-8000-000000000004';
 const admin=new Pool(cfg);
 let pool,server;
 async function boot(){
  pool=new Pool({...cfg,user:'canone_gateway_ci',password:'canone_ci_ephemeral_only'});
  server=await makeServer({gateway:createGateway({verifyUser:makeSupabaseAuthVerifier({url:'https://ns02-test-project.supabase.co',publishableKey:'fake_publishable_key_only_for_ns02',fetchImpl:syntheticAuthFetch}),dbExecutor:makePgExecutor({pool})}),host:'127.0.0.1',port:0});
 }
 async function stop(){if(server){await new Promise(resolve=>server.close(resolve));server=null}if(pool){await pool.end();pool=null}}
 async function post(action,body,user=A){const r=await fetch('http://127.0.0.1:'+server.address().port+'/api/v1/exam/'+action,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+syntheticToken(user)},body:JSON.stringify(body)});return {status:r.status,body:await r.json()}}
 async function ok(action,body){const x=await post(action,body);assert.equal(x.status,200,JSON.stringify(x.body));return x.body.data}
 try{
 await admin.query("UPDATE canone_commerce.subscription SET status='ativa',trial_ends_at=NULL,current_period_start=now()-interval '1 day',current_period_end=now()+interval '15 days' WHERE user_id=$1",[A]);
 await admin.query("UPDATE canone_commerce.entitlement SET revoked_at=NULL WHERE user_id=$1 AND feature_key='cfc.exam' AND source='admin'",[B]);
 await boot();
 const {id}=await ok('start',{formId:form});
 await ok('answer',{attemptId:id,ordinal:1,option:'A'});
 await stop();await boot();
 const partial=await admin.query('SELECT answered_count FROM canone_learning.exam_attempt WHERE id=$1',[id]);
 assert.equal(partial.rows[0].answered_count,1);
 assert.notEqual((await post('reveal',{attemptId:id})).status,200);
 assert.notEqual((await post('answer',{attemptId:id,ordinal:2,option:'B'},B)).status,200);
 await ok('answer',{attemptId:id,ordinal:2,option:'C'});
 await ok('finish',{attemptId:id});
 const receipt=await ok('review',{attemptId:id,ordinal:2});
 assert(receipt.id);
 await stop();await boot();
 const reveal=await ok('reveal',{attemptId:id});assert.equal(reveal.rows.length,2);
 const replay=await ok('review',{attemptId:id,ordinal:2});assert.equal(replay.id,receipt.id);
 const final=await admin.query('SELECT answered_count,correct_count,wrong_count FROM canone_learning.exam_attempt WHERE id=$1 AND user_id=$2',[id,A]);
 assert.deepEqual(final.rows,[{answered_count:2,correct_count:1,wrong_count:1}]);
 const count=await admin.query('SELECT count(*)::int AS n FROM canone_learning.exam_review_receipt WHERE attempt_id=$1',[id]);assert.equal(count.rows[0].n,1);
 assert.notEqual((await post('review',{attemptId:id,ordinal:2},B)).status,200);
 console.log('PASS_I03_BCD_HTTP_PERSISTENCE_RESTART_OWNER_RECEIPT_PROGRESS');
 }finally{await stop();await admin.end()}
});

test('I06 persisted subscription and administrative benefit enforce access after gateway restart',async()=>{
 const A='11111111-1111-4111-8111-111111111111',B='22222222-2222-4222-8222-222222222222',form='00000000-0000-4000-8000-000000000004';
 const admin=new Pool(cfg);let pool,server;
 async function boot(){pool=new Pool({...cfg,user:'canone_gateway_ci',password:'canone_ci_ephemeral_only'});server=await makeServer({gateway:createGateway({verifyUser:makeSupabaseAuthVerifier({url:'https://ns02-test-project.supabase.co',publishableKey:'fake_publishable_key_only_for_ns02',fetchImpl:syntheticAuthFetch}),dbExecutor:makePgExecutor({pool})}),host:'127.0.0.1',port:0})}
 async function stop(){if(server){await new Promise(resolve=>server.close(resolve));server=null}if(pool){await pool.end();pool=null}}
 async function start(u,status){const res=await fetch('http://127.0.0.1:'+server.address().port+'/api/v1/exam/start',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+syntheticToken(u)},body:JSON.stringify({formId:form})});const b=await res.json();assert.equal(res.status,status,JSON.stringify(b));if(status===403)assert.equal(b.error,'FEATURE_NOT_AUTHORIZED');else assert(b.data.id)}
 try{
  await admin.query("UPDATE canone_commerce.entitlement SET revoked_at=now() WHERE user_id=ANY($1::uuid[]) AND source='admin'",[[A,B]]);
  await admin.query("UPDATE canone_commerce.subscription SET status='ativa',trial_ends_at=NULL,current_period_start=now()-interval '1 day',current_period_end=now()+interval '1 day' WHERE user_id=$1",[A]);
  await boot();await start(A,200);await start(B,403);
  await stop();await boot();await start(A,200);
  await admin.query("UPDATE canone_commerce.subscription SET current_period_end=now()-interval '1 minute' WHERE user_id=$1",[A]);
  await start(A,403);
  await admin.query("UPDATE canone_commerce.entitlement SET revoked_at=NULL,expires_at=now()+interval '1 day' WHERE user_id=$1 AND source='admin' AND feature_key='cfc.exam'",[B]);
  await start(B,200);await stop();await boot();await start(B,200);
  await admin.query("UPDATE canone_commerce.entitlement SET revoked_at=now() WHERE user_id=$1 AND source='admin'",[B]);
  await start(B,403);await start(A,403);
  console.log('PASS_I06_PG17_ENTITLEMENT_RESTART_EXPIRY_REVOCATION');
 }finally{await stop();await admin.end()}
});
