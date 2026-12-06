#!/usr/bin/env bash
# F1 A1-A16: one command, shared F1 prerequisite checks, no B import suite.
# A17 is independent review and cannot be automated or self-approved.
set -euo pipefail
CANONE_F1_SCOPE=A bash tests/pg17_f1_ns01_due.sh
bash tests/pg17_ns03_http_real_pg.sh
test -s docs/F1_A16_INDEPENDENT_REVIEW_PACKAGE.md
test -s inventories/s22/F1_A15_OWNER_PERMISSION_MATRIX.json
echo PASS_F1_A_INTEGRATED_COMMAND technical_scope=A1-A16 independent_review=HOLD
