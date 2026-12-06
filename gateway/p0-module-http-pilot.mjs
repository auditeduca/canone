/** Loopback-only synthetic HTTP adapter; identity resolved from a server-held token map. */
import {createServer} from 'node:http';
import {randomBytes} from 'node:crypto';
import {createLearningPilot} from './p0-original-learning-pilot.mjs';
import {createModulePilot} from './p0-module-entitlements-pilot.mjs';
export async function startModuleHttpPilot({bank,registry,syntheticOnly=false,port=0}){
 if(syntheticOnly!==true)throw Error('REFUSE_NON_SYNTHETIC');
 const learning=createLearningPilot({bank,syntheticOnly:true});
 const modules=createModulePilot({learning,registry,syntheticOnly:true});
 const tokens=new Map();
 for(const u of ['student-a','student-b']){tokens.set(randomBytes(32).toString('hex'),u);modules.grant('editor-a',u,'test-http-'+u,Date.now()+3600000)}
 tokens.set(randomBytes(32).toString('hex'),'editor-a');
 const errorStatus={FORBIDDEN:403,FEATURE_NOT_AUTHORIZED:403,NOT_FOUND:404,OBJECT_NOT_FOUND:404,MODULE_HOLD:409,CASE_ALREADY_ANSWERED:409,DUEL_NOT_FINISHED:409};
 const server=createServer(async(req,res)=>{
  const send=(status,data)=>{res.writeHead(status,{'content-type':'application/json; charset=utf-8','cache-control':'no-store','x-content-type-options':'nosniff'});res.end(JSON.stringify(data))};
  try{
   const host=req.headers.host;
   if(!host||!/^127\.0\.0\.1:[0-9]+$/.test(host))return send(403,{ok:false,error:'INVALID_HOST'});
   if(req.headers.origin&&req.headers.origin!=='http://'+host)return send(403,{ok:false,error:'INVALID_ORIGIN'});
   if(req.method!=='POST')return send(405,{ok:false,error:'METHOD_NOT_ALLOWED'});
   if(!['/api/pilot/modules/catalog','/api/pilot/modules/execute','/api/pilot/editorial/queue','/api/pilot/editorial/note','/api/pilot/editorial/history'].includes(req.url))return send(404,{ok:false,error:'NOT_FOUND'});
   const token=/^Bearer ([a-f0-9]{64})$/.exec(req.headers.authorization??'')?.[1],u=tokens.get(token);
   if(!u)return send(401,{ok:false,error:'AUTH_REQUIRED'});
   if(req.headers['content-type']!=='application/json')return send(415,{ok:false,error:'JSON_REQUIRED'});
   let n=0;const chunks=[];for await(const chunk of req){n+=chunk.length;if(n>16384){send(413,{ok:false,error:'PAYLOAD_TOO_LARGE'});return}chunks.push(chunk)}
   let b;try{b=JSON.parse(Buffer.concat(chunks).toString('utf8'))}catch{return send(400,{ok:false,error:'INVALID_JSON'})}
   if(!b||typeof b!=='object'||Array.isArray(b))return send(400,{ok:false,error:'INVALID_FIELDS'});
   if(req.url.startsWith('/api/pilot/editorial/')){
    if(u!=='editor-a')return send(403,{ok:false,error:'FORBIDDEN'});
    const action=req.url.split('/').pop();
    const expected=action==='queue'?[]:action==='note'?['id','note']:['id'];
    if(Object.keys(b).length!==expected.length||expected.some(k=>!Object.hasOwn(b,k)))return send(400,{ok:false,error:'INVALID_FIELDS'});
    const data=action==='queue'?learning.editorialQueue(u):action==='note'?learning.editorialNote(u,b.id,b.note):learning.editorialHistory(u,b.id);
    return send(200,{ok:true,data});
   }
   const catalog=req.url.endsWith('/catalog');
   if(catalog?Object.keys(b).length!==0:(!Object.hasOwn(b,'id')||typeof b.id!=='string'||Object.keys(b).some(k=>!['id','input'].includes(k))))return send(400,{ok:false,error:'INVALID_FIELDS'});
   const data=catalog?modules.catalog(u):modules.execute(u,b.id,b.input);
   return send(200,{ok:true,data});
  }catch(e){const code=typeof e.message==='string'&&/^[A-Z_]{3,80}$/.test(e.message)?e.message:'SERVICE_UNAVAILABLE';return send(errorStatus[code]??(code==='SERVICE_UNAVAILABLE'?503:400),{ok:false,error:code})}
 });
 await new Promise((resolve,reject)=>server.once('error',reject).listen(port,'127.0.0.1',resolve));
 return {url:'http://127.0.0.1:'+server.address().port,tokens:Object.fromEntries([...tokens].map(([token,user])=>[user,token])),close:()=>new Promise(resolve=>server.close(resolve))};
}
