# F2 / F6 — Evidência de endurecimento alpha12

Checkpoint 2026-12-05. Produção NO_GO; F8 permanece última etapa.

Baseline validada: 65ca798bf645a6c2f44218da56b0c2975726980f.
CI: https://github.com/auditeduca/canone/actions/runs/47594239679 — 4/4 jobs success.

## Contratos e evidência
- a2cbb822: descarte de conexão após falha de BEGIN, COMMIT ou rollback.
- 6a5967be: seis cenários sintéticos de ciclo de transação.
- 4a92da37: whitelist de rotas próprias, identidade string UUID, reutilização após COMMIT confirmado.
- 65ca798b: regressões de propriedades herdadas, identidade não string e leitura vazia após COMMIT.
- Arquivos: gateway/alpha12-core.mjs e tests/f1_ns01_srs_gateway.test.mjs.

Os testes de falha de conexão usam dublês; a CI também executa integração HTTP/PG17 descartável, frontend React e Chromium. Não afirmar que as falhas de rede reais foram reproduzidas em PG17. Nenhuma migração remota, licença editorial, Auth gerenciado ou aprovação independente decorre deste checkpoint.

## Próxima prova
Validar o contrato do pool real e falhas de transporte; preservar mapeamento de autorização e limites da transação. Não encerrar os objetos NS01 por associação indireta. F1 mantém 0/182 decisões formalmente encerradas até evidência e signoff conforme fila.

Rollback: reverter os quatro commits em ordem inversa se necessário, somente após análise de impacto e nova CI. Não promover produção.
