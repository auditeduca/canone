import {createServer} from 'node:http';
import {readFileSync,writeFileSync} from 'node:fs';
import {resolve,extname} from 'node:path';
import {startModuleHttpPilot} from '../gateway/p0-module-http-pilot.mjs';
if(process.env.CANONE_SYNTHETIC_TEST_ONLY!=='1'||!/^\/tmp\/canone-i07-[a-zA-Z0-9_-]+\/tokens.json$/.test(process.argv[2]??''))throw Error('REFUSE_NON_SYNTHETIC');
const root=resolve('frontend/modules/dist-test');
const bank=JSON.parse(readFileSync('content/cfc/p0_original_question_bank_v2.json','utf8'));
const registry=JSON.parse(readFileSync('planning/s23/V10_MODULE_ENGINE_CONTRACTS_V1.json','utf8'));
const pilot=await startModuleHttpPilot({bank,registry,syntheticOnly:true});
const server=createServer(async(req,res)=>{
 try{
  if(req.url.startsWith('/api/pilot/')){
   if(req.headers.origin&&req.headers.origin!=='http://'+req.headers.host){res.writeHead(403);res.end();return}
   const chunks=[];let n=0;for await(const chunk of req){n+=chunk.length;if(n>16384){res.writeHead(413);res.end();return}chunks.push(chunk)}
   const headers={'content-type':req.headers['content-type']??'',authorization:req.headers.authorization??''};
   const upstream=await fetch(pilot.url+req.url,{method:req.method,headers,body:Buffer.concat(chunks)});
   res.writeHead(upstream.status,{'content-type':'application/json','cache-control':'no-store'});res.end(await upstream.text());return;
  }
  if(req.method!=='GET'||!/^\/(?:|index\.html|assets\/[A-Za-z0-9_.-]+)$/.test(req.url)){res.writeHead(404);res.end();return}
  const file=resolve(root,req.url==='/'?'index.html':req.url.slice(1));
  const types={'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.css':'text/css; charset=utf-8'};
  res.writeHead(200,{'content-type':types[extname(file)]??'application/octet-stream','cache-control':'no-store','x-content-type-options':'nosniff'});res.end(readFileSync(file));
 }catch{if(!res.headersSent)res.writeHead(500);res.end()}
});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
writeFileSync(process.argv[2],JSON.stringify({url:'http://127.0.0.1:'+server.address().port,token:pilot.tokens['student-a']}),{mode:0o600});
process.on('SIGTERM',()=>{server.closeAllConnections();server.close();pilot.close().finally(()=>process.exit(0))});
