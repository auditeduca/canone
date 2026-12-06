import React,{useState} from 'react';
const money=n=>new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'}).format(n/100);
export function AccountingForms({id,busy,execute,result}){
 const depreciation=id==='calculadoras';
 const [fields,setFields]=useState(()=>depreciation?{cost:'60000',residual:'12000',years:'8'}:{principal:'1000',rateBps:'1',periods:'12'});
 const [error,setError]=useState('');
 const labels=depreciation?{cost:'Custo de aquisição (R$)',residual:'Valor residual (R$)',years:'Vida útil (anos)'}:{principal:'Capital inicial (R$)',rateBps:'Taxa por período (%)',periods:'Número de períodos'};
 function scaled(s){if(!/^\d{1,10}(?:\.\d{1,2})?$/.test(s))throw Error('Informe valores positivos com até duas casas decimais.');const [whole,frac='']=s.split('.');return Number(whole)*100+Number(frac.padEnd(2,'0'))}
 function integer(s){if(!/^\d{1,3}$/.test(s))throw Error('Informe um número inteiro de períodos.');return Number(s)}
 function submit(e){e.preventDefault();setError('');try{const data=depreciation?{cost:scaled(fields.cost),residual:scaled(fields.residual),years:integer(fields.years)}:{principal:scaled(fields.principal),rateBps:scaled(fields.rateBps),periods:integer(fields.periods)};if(depreciation&&(data.residual>data.cost||data.years<1||data.years>100))throw Error('Confira valor residual e vida útil.');if(!depreciation&&(data.rateBps>10000||data.periods<1||data.periods>120))throw Error('Confira taxa e número de períodos.');execute(data)}catch(e){setError(e.message)}}
 return <div><form className="account-form" onSubmit={submit}>{Object.entries(labels).map(([k,label])=><label key={k} htmlFor={'acc-'+k}>{label}<input id={'acc-'+k} type="number" min="0" step={['years','periods'].includes(k)?'1':'0.01'} required disabled={busy} value={fields[k]} onChange={e=>setFields(x=>({...x,[k]:e.target.value}))}/></label>)}<button disabled={busy}>Calcular</button></form>{error&&<p role="alert">{error}</p>}
 {result&&<dl className="account-result" aria-label="Resultado calculado">{(depreciation?[['Base depreciável',result.baseCents],['Depreciação anual',result.annualCents],['Depreciação no último ano',result.finalYearCents]]:[['Juros simples',result.interestCents],['Montante',result.totalCents]]).filter(([,v])=>Number.isSafeInteger(v)).map(([label,v])=><React.Fragment key={label}><dt>{label}</dt><dd>{money(v)}</dd></React.Fragment>)}</dl>}</div>
}
