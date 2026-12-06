# Cânone — execução unificada F1–F8

`bash tests/canone_all_phases.sh offline` executa controles das oito fases, em Node 22 e Python 3. Não instala dependências ou cria banco remoto.

`bash tests/canone_all_phases.sh all` executa os mesmos controles e F1/F2 PG17 real, requerendo o ambiente descartável e fixtures previamente provisionados pela CI. A CI usa os modos offline e pg17 em jobs separados e mantém os testes browser, PGlite, 277 regressões históricas e build React já existentes.

F5: regressão parcial de entitlement, não implementação integral de administração/pagamento. F6: direitos e gates parciais. F7: versionamento e gate de produção, não implantação. F8: prontidão offline; Auth e Supabase gerenciados permanecem HOLD. Nenhuma aprovação independente ou publicação decorre do comando. Falhas são reportadas e retornam código não zero.

CI 213 falhou por evento error assíncrono de cliente pg durante encerramento administrativo; tratamento do cliente ativo e teste de transporte revisados. Confirmação exige nova CI.
