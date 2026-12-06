# V09–V12 — module and entitlement pilot

`bash tests/canone_vertical_v09_v12.sh` runs synthetic subscription, module routing, source registry and NO-GO checks. Integrated into `bash tests/canone_all_phases.sh all` with the existing provisioned CI environment.

V09: synthetic operator grant, expiry, revocation and replay-safe receipt. No billing integration, persistent subscription or managed identity.
V10: 26 canonical module contracts, seven limited adapters to existing in-memory functions. Remaining 19 explicitly HOLD. Adapter is not a complete module; glossário and caderno-erros currently reuse library/due projections, not their final experiences.
V11: fail-closed module dispatch and access regression only. Accessibility and performance certification remain outstanding; existing Chromium suite unchanged.
V12: confirms production gate exit 41. No deployment, external database, release authorization or independent approval. Supabase remains F8.
