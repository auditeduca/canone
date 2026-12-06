# F1-A16 — Pacote de revisão independente dos proprietários de runtime

Estado: **HOLD_INDEPENDENT_REVIEW / NO_GO**. Escopo: PostgreSQL 17 descartável; nenhuma implantação remota, certificação normativa ou aprovação humana implícita.

## Evidências e critérios

| Controle | Evidência | Resultado observado |
|---|---|---|
| A1–A10 | [CI 189](https://github.com/auditeduca/canone/actions/runs/47610499449) | 7 proprietários, 36 políticas, 16 relações FORCE RLS, rollback limpo |
| A11–A13 | [CI 199](https://github.com/auditeduca/canone/actions/runs/47612756592) | 2 ciclos persistentes de instalação e reversão, ACL original restaurada |
| A14 | [CI 200](https://github.com/auditeduca/canone/actions/runs/47612978505) | HTTP real, PostgreSQL real, autenticação sintética; isolamento e ocultação de registros de terceiros |
| A15 | [commit cfaf160b](https://github.com/auditeduca/canone/commit/cfaf160bf19a97a24c9d12357049a16f8cbb4688) | Matriz e teste efetivo por coluna implementados; nova CI requerida |

## Artefatos sob revisão

- staging/supabase/runtime/011_segregated_runtime_owners.candidate.sql.txt
- staging/supabase/runtime/012_owner_install_rehearsal.candidate.sql.txt
- staging/supabase/runtime/013_owner_reversal_rehearsal.candidate.sql.txt
- inventories/s22/F1_A15_OWNER_PERMISSION_MATRIX.json
- tests/sql/f1_a15_owner_permissions_ephemeral.sql
- tests/pg17_f1_ns01_due.sh
- tests/pg17_ns03_http_real_pg.sh
- tests/ns03_http_pg17.test.mjs

## Procedimento de revisão independente

1. Fixar SHA, verificar integridade dos artefatos e resultados da CI correspondentes.
2. Revisar cada papel, concessão, política e função, incluindo dependências transitivas, EXECUTE PUBLIC, search_path, membership, FORCE RLS e privilégios de coluna.
3. Confirmar o teste de instalação/reinstalação e reversão com comparação de ACL original.
4. Confirmar os testes HTTP positivos e negativos, inclusive assinatura paga, revogação, acesso cruzado e idempotência.
5. Avaliar divergência semântica: tentativa de terceiro e inexistente retornam 404; preservar não divulgação de existência.
6. Conferir as limitações de autenticação sintética, ambiente descartável e função SRS com sufixo CI; não inferir compatibilidade com Supabase real.
7. Registrar achados, severidade, responsáveis, evidência de remediação e reteste. Não fechar com achados críticos ou altos não aceitos formalmente.
8. Registrar decisão independente, identidade do revisor, data, SHA revisado, URL da execução, escopo aprovado e riscos residuais.

## Referenciais (mapeamento de objetivos, não certificação)

NIST SP 800-53 AC-3, AC-5, AC-6, AU-9, CM-3, SA-11, SI-7; OWASP ASVS 5.0 (autorização, autenticação e proteção de dados); documentação PostgreSQL 17 (RLS, privilégios, SECURITY DEFINER e transações). A aderência integral a normas licenciadas não foi estabelecida.

## Registro de decisão A17

- Revisor independente: PENDENTE
- SHA homologado: PENDENTE
- Evidência CI final: PENDENTE
- Achados e riscos residuais: PENDENTE
- Decisão: HOLD
- Autorização de implantação: NÃO CONCEDIDA
- Supabase operacional: NÃO ALTERADO

Não substituir revisão independente por autocertificação nem fechar os 182 objetos históricos com base nesta evidência parcial.
