# F1 — Comando mestre de execução técnica

Baseline comprovada: [CI 207](https://github.com/auditeduca/canone/actions/runs/47613861396), commit bc8599a52df4f3d063aad15c7877b521e3c28f26.

## Execução

- `bash tests/f1_master_integrated.sh offline`: C/D e F/G, sem banco.
- `bash tests/f1_master_integrated.sh pg17`: A/B, banco descartável previamente provisionado pelas etapas alpha7/alpha8/alpha9 da CI.
- `bash tests/f1_master_integrated.sh all`: ambas as frentes, requer ambiente PG17 descartável já provisionado e dependências da CI. Não provisiona o ambiente sozinho.

A CI executa as duas frentes em jobs separados para preservar isolamento e paralelismo. Cada frente registra código de saída, duração, SHA e run ID em F1_MASTER_REPORT. Falhas e ausência de marcador final retornam erro. O relatório não substitui evidências individuais.

## Pendências explícitas

A17/E: revisão independente e decisão individual sobre 182 declarações. F/G: autenticação gerenciada, direitos reais, autorização editorial e controles ainda não demonstrados. D: equivalência semântica e pacote de implantação não homologados. F8: Supabase exclusivo por último. Nenhum PASS técnico autoriza produção.

## Critério de fechamento

CI integral aprovada e revisão independente registrada, com SHA, responsável, evidência positiva/negativa e rollback. Enquanto houver dependências abertas, HOLD / NO_GO. Sem autoassinatura.
