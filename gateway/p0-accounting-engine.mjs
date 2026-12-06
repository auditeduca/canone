/** M01 — deterministic original accounting exercises, integer cents, no normative certification. */
const fail=c=>{throw Error(c)};
const amount=n=>{if(!Number.isSafeInteger(n)||n<0||n>1e12)fail('INVALID_AMOUNT');return n};
const chart=Object.freeze({cash:'asset',stock:'asset',equipment:'asset',suppliers:'liability',capital:'equity',sales:'revenue',cost:'expense'});
const fixture=()=>[
 {id:'J1',debit:'cash',credit:'capital',cents:1000000},
 {id:'J2',debit:'stock',credit:'cash',cents:300000},
 {id:'J3',debit:'cash',credit:'sales',cents:250000},
 {id:'J4',debit:'cost',credit:'stock',cents:150000}
];
export function ledger(entries){
 if(!Array.isArray(entries)||entries.length>1000)fail('INVALID_JOURNAL');
 const totals=Object.fromEntries(Object.keys(chart).map(k=>[k,{debit:0,credit:0}]));
 const seen=new Set();
 for(const e of entries){
  if(!e||typeof e.id!=='string'||!e.id||seen.has(e.id)||!Object.hasOwn(chart,e.debit)||!Object.hasOwn(chart,e.credit)||e.debit===e.credit||amount(e.cents)===0)fail('INVALID_ENTRY');
  seen.add(e.id);totals[e.debit].debit+=e.cents;totals[e.credit].credit+=e.cents;
 }
 const trial=Object.entries(totals).map(([account,v])=>({account,...v,balance:v.debit-v.credit}));
 const sum=kind=>trial.filter(x=>chart[x.account]===kind).reduce((s,x)=>s+x.balance,0);
 const revenue=0-sum('revenue'),expenses=sum('expense'),profit=revenue-expenses;
 const assets=sum('asset'),liabilities=0-sum('liability'),equity=0-sum('equity')+profit;
 if(assets!==liabilities+equity)fail('UNBALANCED');
 return {trial,dre:{revenue,expenses,profit},balance:{assets,liabilities,equity},unit:'BRL_CENTS'};
}
export function depreciation(cost,residual,years){
 amount(cost);amount(residual);if(residual>cost||!Number.isInteger(years)||years<1||years>100)fail('INVALID_DEPRECIATION');
 const base=cost-residual,annual=Math.floor(base/years);
 return {annualCents:annual,finalYearCents:base-annual*(years-1),baseCents:base};
}
export function simpleInterest(principal,rateBps,periods){
 amount(principal);if(!Number.isInteger(rateBps)||rateBps<0||rateBps>10000||!Number.isInteger(periods)||periods<1||periods>120)fail('INVALID_RATE_OR_PERIOD');
 const interest=Number((BigInt(principal)*BigInt(rateBps)*BigInt(periods)+5000n)/10000n);
 if(!Number.isSafeInteger(principal+interest))fail('AMOUNT_OVERFLOW');
 return {interestCents:interest,totalCents:principal+interest};
}
export function accountingModule(id,input={}){
 if(!input||typeof input!=='object'||Array.isArray(input))fail('INVALID_INPUT');
 const rows=input.entries??fixture();
 switch(id){
 case 'contabilidade-ilustrada': return {entries:rows,explanation:'Cada lançamento possui débito e crédito de igual valor.',...ledger(rows)};
 case 'laboratorio': return ledger(input.entries??rows);
 case 'calculadoras': return depreciation(input.cost??6000000,input.residual??1200000,input.years??8);
 case 'dre-interativa': return ledger(input.entries??rows).dre;
 case 'balanco-3d': return {...ledger(input.entries??rows).balance,representation:'2D_DATA_ONLY'};
 case 'diario-e-razao': return {journal:rows,trial:ledger(rows).trial};
 case 'matematica': return simpleInterest(input.principal??100000,input.rateBps??100,input.periods??12);
 default: fail('UNKNOWN_ACCOUNTING_MODULE');
 }
}
