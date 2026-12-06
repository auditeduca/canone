#!/usr/bin/env bash
# F1 A+B: single fail-closed CI command; uses existing guards in both scripts.
set -euo pipefail
CANONE_F1_SCOPE=AB bash tests/pg17_f1_ns01_due.sh
bash tests/pg17_ns03_http_real_pg.sh
echo PASS_F1_AB_INTEGRATED_COMMAND
