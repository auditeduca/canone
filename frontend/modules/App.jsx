import React,{useState} from 'react';
import {createRoot} from 'react-dom/client';
import {moduleClient} from './client.mjs';
import './styles.css';
import {AccountingForms} from './AccountingForms.jsx';
import {JournalForms} from './JournalForms.jsx';
const names=["Simulados","Flashcards","Mapas Mentais","Contabilidade Ilustrada","Guia de Bolso","Plano de Estudos","Laboratório Contábil","Calculadoras Contábeis","CPC Visual","DRE Interativa","Balanço Patrimonial 3D","Diário e Razão","Auditoria na Prática","Perícia Contábil","Contabilidade Pública","Matemática Financeira","Duelo de Questões","Simulado Adaptativo","Banco de Questões","Glossário Contábil","Podcast de Revisão","Videoaulas Interativas","Casos Práticos","Caderno de Erros","Dashboard de Aprovação","Cânone Offline"];
export function App(){
 const [token,setToken]=useState(''),[modules,setModules]=useState([]),[selected,setSelected]=useState(null),[result,setResult]=useState(null),[message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const [exam,setExam]=useState(null),[answers,setAnswers]=useState({}),[pending,setPending]=useState(null),[finished,setFinished]=useState(false);
 const api=moduleClient({getToken:()=>token});
 async function act(fn){setBusy(true);setMessage('');try{await fn()}catch(e){setMessage(e.message)}finally{setBusy(false)}}
 const connect=()=>act(async()=>{setModules(await api.catalog());setSelected(null);setResult(null)});
 const resetExam=()=>{setExam(null);setAnswers({});setPending(null);setFinished(false)};
 const open=m=>act(async()=>{setSelected(m);setResult(null);resetExam();const data=await api.execute(m.id);setResult(data);if(m.id==='simulados'){const questions=await api.execute('reposicao');setExam({id:data.id,questions})}});
 const examAnswer=(ordinal,option)=>{setPending({ordinal,option});return act(async()=>{try{await api.execute('simulados',{action:'answer',attemptId:exam.id,ordinal,option});setAnswers(prev=>({...prev,[ordinal]:option}))}finally{setPending(null)}})};
 const finishExam=()=>act(async()=>{const score=await api.execute('simulados',{action:'finish',attemptId:exam.id});setResult(score);setFinished(true)});
 const revealExam=()=>act(async()=>setResult(await api.execute('simulados',{action:'reveal',attemptId:exam.id})));
 const reviewExam=ordinal=>act(async()=>{await api.execute('simulados',{action:'review',attemptId:exam.id,ordinal});setMessage('Revisão registrada')});
 const answer=i=>act(async()=>setResult(await api.execute(selected.id,{action:'answer',choice:i})));
 return <main><header><h1>Cânone • laboratório educacional</h1><p>Ambiente sintético — não autorizado para produção.</p></header>
 <form onSubmit={e=>{e.preventDefault();connect()}}><label htmlFor="token">Token experimental</label><input id="token" disabled={busy} type="password" value={token} onChange={e=>{setToken(e.target.value);setModules([]);setSelected(null);setResult(null);resetExam()}} autoComplete="off"/><button disabled={busy}>Conectar</button></form>
 <a className="skip" href="#conteudo">Ir para conteúdo</a>
 <p role="status" aria-live="polite">{busy?'Carregando…':message}</p>
 <nav aria-label="Módulos educacionais"><ul>{modules.map((m,i)=><li key={m.id}><button disabled={busy||!m.available} onClick={()=>open(m)}>{names[i]??m.id}</button></li>)}</ul></nav>
 {selected&&<section id="conteudo" tabIndex={-1} aria-label="Resultado do módulo" aria-busy={busy}><h2>{names[modules.findIndex(x=>x.id===selected.id)]??selected.id}</h2>
 {['calculadoras','matematica'].includes(selected.id)&&<AccountingForms key={selected.id} id={selected.id} busy={busy} result={result} execute={input=>act(async()=>setResult(await api.execute(selected.id,input)))}/>}
 {['laboratorio','dre-interativa','balanco-3d','diario-e-razao','contabilidade-ilustrada'].includes(selected.id)&&<JournalForms key={selected.id} id={selected.id} busy={busy} result={result} execute={input=>act(async()=>setResult(await api.execute(selected.id,input)))}/>}
 {result?.choices&&Array.isArray(result.choices)?<><p>{result.facts}</p>{result.choices.map((x,i)=><button key={i} disabled={busy} onClick={()=>answer(i)}>{x}</button>)}</>:null}
 {selected.id==='simulados'&&exam&&<div aria-label="Jornada do simulado">
 <p>Respondidas: {Object.keys(answers).length}/{exam.questions.length}</p>
 {!finished&&exam.questions.map(q=><fieldset key={q.ordinal}><legend>{q.ordinal}. {q.prompt}</legend>{Object.entries(q.choices).map(([key,value])=><label key={key} className="option"><input type="radio" name={'q-'+q.ordinal} checked={(pending?.ordinal===q.ordinal?pending.option:answers[q.ordinal])===key} disabled={busy} onChange={()=>examAnswer(q.ordinal,key)}/>{key}. {value}</label>)}</fieldset>)}
 {!finished?<button disabled={busy||Object.keys(answers).length!==exam.questions.length} onClick={finishExam}>Finalizar simulado</button>:<><button disabled={busy} onClick={revealExam}>Consultar gabarito</button><button disabled={busy} onClick={()=>reviewExam(1)}>Revisar questão 1</button></>}
 </div>}
 {result!==null&&<pre>{JSON.stringify(result,null,2)}</pre>}</section>}</main>
}
createRoot(document.getElementById('root')).render(<App/>);
