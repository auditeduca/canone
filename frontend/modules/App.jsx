import React,{useState} from 'react';
import {createRoot} from 'react-dom/client';
import {moduleClient} from './client.mjs';
import './styles.css';
const names=["Simulados","Flashcards","Mapas Mentais","Contabilidade Ilustrada","Guia de Bolso","Plano de Estudos","Laboratório Contábil","Calculadoras Contábeis","CPC Visual","DRE Interativa","Balanço Patrimonial 3D","Diário e Razão","Auditoria na Prática","Perícia Contábil","Contabilidade Pública","Matemática Financeira","Duelo de Questões","Simulado Adaptativo","Banco de Questões","Glossário Contábil","Podcast de Revisão","Videoaulas Interativas","Casos Práticos","Caderno de Erros","Dashboard de Aprovação","Cânone Offline"];
export function App(){
 const [token,setToken]=useState(''),[modules,setModules]=useState([]),[selected,setSelected]=useState(null),[result,setResult]=useState(null),[message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const api=moduleClient({getToken:()=>token});
 async function act(fn){setBusy(true);setMessage('');try{await fn()}catch(e){setMessage(e.message)}finally{setBusy(false)}}
 const connect=()=>act(async()=>{setModules(await api.catalog());setSelected(null);setResult(null)});
 const open=m=>act(async()=>{setSelected(m);setResult(null);setResult(await api.execute(m.id))});
 const answer=i=>act(async()=>setResult(await api.execute(selected.id,{action:'answer',choice:i})));
 return <main><header><h1>Cânone • laboratório educacional</h1><p>Ambiente sintético — não autorizado para produção.</p></header>
 <form onSubmit={e=>{e.preventDefault();connect()}}><label htmlFor="token">Token experimental</label><input id="token" disabled={busy} type="password" value={token} onChange={e=>{setToken(e.target.value);setModules([]);setSelected(null);setResult(null)}} autoComplete="off"/><button disabled={busy}>Conectar</button></form>
 <p role="status" aria-live="polite">{busy?'Carregando…':message}</p>
 <nav aria-label="Módulos educacionais"><ul>{modules.map((m,i)=><li key={m.id}><button disabled={busy||!m.available} onClick={()=>open(m)}>{names[i]??m.id}</button></li>)}</ul></nav>
 {selected&&<section aria-label="Resultado do módulo"><h2>{names[modules.findIndex(x=>x.id===selected.id)]??selected.id}</h2>
 {result?.choices&&Array.isArray(result.choices)?<><p>{result.facts}</p>{result.choices.map((x,i)=><button key={i} disabled={busy} onClick={()=>answer(i)}>{x}</button>)}</>:null}
 {result!==null&&<pre>{JSON.stringify(result,null,2)}</pre>}</section>}</main>
}
createRoot(document.getElementById('root')).render(<App/>);
