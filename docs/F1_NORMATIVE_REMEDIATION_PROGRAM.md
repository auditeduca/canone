# F1 — Programa de remediação fundamentado em evidências
Status: NO-GO / HOLD. Baseline a935216808efc18839aca526433daeffd7b86c90.
Escopo exclusivo auditeduca/canone main; PostgreSQL 17 descartável; F8 Supabase exclusivo por último.
## Referências
- PostgreSQL 17: https://www.postgresql.org/docs/17/sql-createfunction.html ; https://www.postgresql.org/docs/17/ddl-rowsecurity.html ; https://www.postgresql.org/docs/17/ddl-priv.html ; https://www.postgresql.org/docs/17/mvcc-serialization-failure-handling.html
- NIST SP 800-53 Rev 5: AC-3, AC-5, AC-6, AU-9, CM-3, SA-11, SI-7 (mapeamento proposto): https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final
- OWASP ASVS 5.0: https://asvs.owasp.org/
- ISO/IEC 27001:2022 https://www.iso.org/standard/27001 ; ISO/IEC/IEEE 29119-2:2021 https://www.iso.org/standard/79428.html ; ISO/IEC 25010:2023 https://www.iso.org/standard/78176.html
ISO: escopo público consultado, não texto licenciado; sem certificação alegada.
## A — P0: owners SECURITY DEFINER
Evidência CI173 https://github.com/auditeduca/canone/actions/runs/47603565828.
Assinaturas: canone_ops.can_use_feature(uuid,text), exam_answer(uuid,integer,text), exam_finish(uuid), exam_reveal(uuid), exam_start(uuid), exam_to_srs(uuid,integer), srs_due_private_ci(uuid,integer).
1. Extrair pg_get_functiondef, dependências estáticas e dinâmicas, chamadas transitivas, ACL, RLS e triggers de cada assinatura. Revisar funções que dependem de current_user, auth.uid, claims e roles.
2. Criar papéis candidatos segregados entitlement/exam/SRS, NOLOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB NOREPLICATION. Não conceder membership a browser/gateway; não possuir tabelas. Conceder USAGE e operações específicas por relação/coluna e policy restrita, sem grants globais. Não usar USING true como substituto de autorização.
3. Transferir ownership transacionalmente, proteger search_path com pg_catalog e pg_temp por último, qualificar objetos, revogar PUBLIC/anon/authenticated e conceder EXECUTE apenas ao chamador previsto. Confirmar ACL efetiva inclusive herança. Não confiar em GUC fornecida por browser; gateway verifica token e vincula identidade.
4. Executar regressão anterior sob novos owners, não apenas catálogo: entitlement ativo/revogado, início/resposta/finalização/revelação/SRS, duas identidades, ataques cross-user, anônimo, concorrência, falha e rollback. Verificar RLS ativa e FORCE, sem superuser/BYPASSRLS. Testar impossibilidade de SET ROLE pelo gateway. Testar chamadas transitivas.
5. Aceite: 7/7 proprietários seguros, 0 escaladas, todos testes positivos/negativos e CI PASS; revisão independente. Rollback em transação descartável; nunca reabrir acesso em produção.
## B — P0: importação
Contrato de entrada versionado, fonte/hash/direitos, staging sem publicação, validação completa de edição/trilha/formulário/questões/gabarito/alternativas, chaves naturais e constraints, transação única, lock por identidade de importação, idempotência e rejeição de mesmo ID com hash divergente; retry integral limitado para 40001. Testar importação sintética válida, replay, duplicidade, FK inválida, falha intermediária, concorrência, selagem e zero resíduos. Direitos ausentes HOLD, sem acervo real.
## C — P1: acelerador
Executar scripts/canone_f1_accelerator.py na CI; validar erros de hash, contagem, dependências, gate estrito e saída JSON. Separar jobs independentes em containers distintos, sem segredos remotos. Não interpretar HOLD como aprovação de release. Evidência: logs, SHA, exit codes, duração, artefatos; testar falhas injetadas e baseline.
## D — P0: contratos SQL
Para cada 182 declarações manter fonte/hash, alvo, decisão semântica, diferenças, testes de comportamento e rollback. Promover candidatos de testes para pacote SQL versionado somente após review e regressão; preservar 90 tabelas, 30 migrations históricas e 14 schemas mapeados; não confundir funções experimentais com produção. Testar atualização, concorrência, invariantes de publicação, gabarito definitivo, anulação, projeção da versão vigente, histórico imutável.
## E — P0: homologação
182/182 vínculos experimentais não equivalem a 182 homologações. Exigir decisão individual, SHA, link CI, prova positiva/negativa, revisão independente autenticada e rollback. Sem autoassinatura. HOLD explícito se dependência externa. Gate F1 permanece fechado até todos os critérios.
## F — P0: autorização
Matriz anon/authenticated/service e papéis de negócio; identidade confiável, escopo, expiração/revogação, allowlist de campos, RLS e ACL; provar acesso positivo público quando direitos permitem, staff por concessão válida, admin por autorização explícita, auditoria e negação cross-user. Solicitações LGPD via servidor com status/prazo controlados. Testes com duas identidades e token sintético; Auth gerenciado F8.
## G — P0: direitos
Proveniência por fonte, licença, titular, escopo de uso, validade, hash, decisão de publicação e revisão. Sem prova manter quarentena/HOLD. Testar bloqueio e expiração. Não publicar conteúdo não autorizado.
## Sequência
A e B em ambientes descartáveis independentes; C automatiza verificação; D consolida contratos aprovados; F/G são gates transversais; E revisão final. Um commit coerente por pacote validado, sem force push ou novas branches. F1 não encerrada. Percentuais de maturidade são estimativas, cobertura e homologação são contagens distintas.
