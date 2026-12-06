// F2: actual PostgreSQL connection termination, not a mocked pool.
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {createRequire} from 'node:module';
import {makePgExecutor,FEATURE_KEY} from '../gateway/alpha12-core.mjs';
const env=process.env;
if(env.GITHUB_ACTIONS!=='true'||env.CANONE_CI_PG17_ONLY!=='yes'||env.CANONE_SYNTHETIC_TEST_ONLY!=='1'||!/^[a-f0-9]{12,64}$/.test(env.CANONE_CI_PG17_CONTAINER??'')||!/^\d{4,5}$/.test(env.CANONE_CI_PG17_PORT??'')||['DATABASE_URL','SUPABASE_DB_URL','SUPABASE_DB_PASSWORD','SUPABASE_SERVICE_ROLE_KEY','CANONE_PG_DSN','CANONE_SUPABASE_URL'].some(k=>env[k]))throw Error('REFUSE_F2_NON_EPHEMERAL');
const require=createRequire(new URL('../source-s22/backend/package.json',import.meta.url));
const {Pool}=require('pg');
const settings={host:'127.0.0.1',port:Number(env.CANONE_CI_PG17_PORT),database:'canone_alpha7_ci',ssl:false,max:1,connectionTimeoutMillis:3000};
const user='11111111-1111-4111-8111-111111111111';
test('real connection loss in active transaction discards backend and restores isolated request',async()=>{
 const admin=new Pool({...settings,user:'postgres',password:'synthetic_ci_only_not_real'});
 const pool=new Pool({...settings,user:'canone_gateway_ci',password:'canone_ci_ephemeral_only'});
 pool.on('error',()=>{});
 let killedPid,discarded,armed=true;
 try{
  const injected={connect:async()=>{
   const c=await pool.connect();
   const pid=(await c.query('SELECT pg_backend_pid() AS pid')).rows[0].pid;
   return {on:(...args)=>c.on(...args),removeListener:(...args)=>c.removeListener(...args),query:async(sql,args)=>{
    if(armed&&sql.startsWith('SELECT canone_ops.exam_start')){
     armed=false;killedPid=pid;
     assert.equal((await admin.query('SELECT pg_terminate_backend($1,5000) AS killed',[pid])).rows[0].killed,true);
    }
    return c.query(sql,args);
   },release:(flag)=>{if(pid===killedPid)discarded=flag;c.release(flag);}};
  }};
  const executor=makePgExecutor({pool:injected});
  const request={userId:user,featureKey:FEATURE_KEY,method:'exam_start',args:['00000000-0000-4000-8000-000000000004']};
  const count=async()=> (await admin.query('SELECT count(*)::int AS n FROM canone_learning.exam_attempt WHERE user_id=$1',[user])).rows[0].n;
  const before=await count();
  await assert.rejects(executor(request),e=>e.code==='DATABASE_UNAVAILABLE');
  assert.equal(discarded,true);
  assert.equal(await count(),before,'no attempt committed after backend termination');
  const clean=await pool.query("SELECT pg_backend_pid() AS pid,current_user,current_setting('request.jwt.claim.sub',true) AS sub");
  assert.notEqual(clean.rows[0].pid,killedPid);
  assert.equal(clean.rows[0].current_user,'canone_gateway_ci');
  assert([null,''].includes(clean.rows[0].sub));
  const result=await executor(request);
  assert.match(result.id,/^[0-9a-f-]{36}$/i);
  assert.equal(await count(),before+1);
  console.log('PASS_F2_REAL_PG17_TRANSPORT_LOSS_ROLLBACK_RECOVERY');
 }finally{await pool.end();await admin.end();}
});
