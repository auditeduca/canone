/** Same-origin module transport, no persisted token. */
export function moduleClient({getToken,fetchImpl=globalThis.fetch}){
 async function send(route,body){
  const token=await getToken();if(typeof token!=='string'||!/^[a-f0-9]{64}$/.test(token))throw Error('AUTH_REQUIRED');
  const r=await fetchImpl('/api/pilot/modules/'+route,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},body:JSON.stringify(body),cache:'no-store',credentials:'same-origin'});
  const p=await r.json();if(!r.ok||p?.ok!==true)throw Error(p?.error??'SERVICE_UNAVAILABLE');return p.data;
 }
 return {catalog:()=>send('catalog',{}),execute:(id,input)=>send('execute',{id,...(input===undefined?{}:{input})})};
}
