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
