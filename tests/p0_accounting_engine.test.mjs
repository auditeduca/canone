import assert from 'node:assert/strict';
import {test} from 'node:test';
import {ledger,depreciation,simpleInterest,accountingModule} from '../gateway/p0-accounting-engine.mjs';
test('M01 shared ledger reconciles DRE and balance in integer cents',()=>{
 const r=accountingModule('contabilidade-ilustrada');
 assert.deepEqual(r.dre,{revenue:250000,expenses:150000,profit:100000});
 assert.deepEqual(r.balance,{assets:1100000,liabilities:0,equity:1100000});
 assert.equal(r.trial.reduce((s,x)=>s+x.balance,0),0);
 assert.deepEqual(accountingModule('dre-interativa'),r.dre);
 assert.equal(accountingModule('balanco-3d').equity,1100000);
 assert.equal(accountingModule('diario-e-razao').journal.length,4);
 assert.deepEqual(accountingModule('laboratorio'),ledger(r.entries));
});
test('M01 validates calculations and rejects unsafe journal inputs',()=>{
 assert.deepEqual(depreciation(6000000,1200000,8),{annualCents:600000,finalYearCents:600000,baseCents:4800000});
 assert.equal(depreciation(100,0,3).finalYearCents,34);
 assert.deepEqual(simpleInterest(100000,100,12),{interestCents:12000,totalCents:112000});
 assert.equal(accountingModule('calculadoras').annualCents,600000);
 assert.equal(accountingModule('matematica').totalCents,112000);
 assert.throws(()=>depreciation(1,2,1),/INVALID/);
 assert.throws(()=>simpleInterest(100,-1,1),/INVALID/);
 assert.throws(()=>ledger([{id:'x',debit:'constructor',credit:'capital',cents:1}]),/INVALID/);
 assert.throws(()=>ledger([{id:'x',debit:'cash',credit:'capital',cents:0.1}]),/INVALID/);
 assert.throws(()=>ledger([{id:'x',debit:'cash',credit:'cash',cents:10}]),/INVALID/);
});
