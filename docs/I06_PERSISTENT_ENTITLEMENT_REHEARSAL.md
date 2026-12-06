# I06 — durable commercial authorization rehearsal

Extends the I03 disposable PostgreSQL clone with real HTTP gateway restarts. Verifies active subscription, expiration, administrative grant, revocation, and separate identities. Writes are CI-only admin fixture changes using existing commerce tables; no billing provider, payment webhook, persistent 26-module authorization or production administration API. Existing alpha9 permission regression remains intact. Runs in the unified PG17 lane. Production NO_GO.
