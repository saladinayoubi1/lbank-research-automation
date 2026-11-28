# NEXUS Durable Decision Log

This is an append-oriented log. Do not rewrite history to make later decisions look inevitable. Mark superseded decisions explicitly.

## 2026-08-07 — Durable memory is part of the architecture
Status: ACTIVE

Decision: Project continuity must not depend on any single ChatGPT conversation, browser session, laptop process, or optional model provider. Important goals, constraints, architecture decisions, current state, failure lessons and recovery procedures belong in repository-owned durable memory.

Reason: Long-running chat context can become unavailable or incomplete. Losing a chat must not reset project direction.

## 2026-08-07 — Incremental autonomy, not unrestricted autonomy
Status: ACTIVE

Decision: NEXUS receives authority in bounded layers. Low-risk retries, health checks and reversible recovery can be automated. Changes to core goals, security boundaries, destructive operations, credentials, production/release authority and other high-impact decisions require explicit human authorization unless a later reviewed policy narrowly delegates them.

## 2026-08-07 — Memory stores decisions, not secrets or full private transcripts
Status: ACTIVE

Decision: Persist concise operational facts, decisions and lessons. Do not persist API keys, passwords, tokens, private financial credentials, or unnecessary verbatim chat history.

## Historical anchors imported from project handoff
Status: ACTIVE unless superseded by newer repository evidence

- Research-only scope; no real trading or financial-account control.
- LBank and Bybit data namespaces must not be silently mixed.
- Invalid/gapped market data must not be promoted to research-ready merely to keep pipelines moving.
- Bybit official Spot archives became the approved historical source after the documented LBank quality findings; current repository evidence must be consulted for the latest dataset status.

## 2026-08-08 — LBank historical gaps remain fail-closed
Status: ACTIVE

Evidence: `main` at `914c8e3d70fe598407f4e7e2b06a6152b74d5015`, `data/market/_data_readiness.md` evaluated `2026-08-07T20:23:51Z`, blocker #125.

Decision: 19 of 21 tracked LBank symbol/timeframe series are not research-ready because historical continuity checks fail. Current freshness is within policy and duplicate/off-grid counts are zero, so the active blocker is persistent historical gaps, not present collector staleness. Only `aero_usdt/hour4` and `agt_usdt/hour4` are currently ready.

Policy: Keep all affected series excluded from Backtest, Strategy Lab, Decision Engine and Paper Trading. Missing intervals remain `unknown/unavailable` until deterministic reconciliation proves that an approved public source exposes the candle. Never fabricate/interpolate candles or silently mix exchange namespaces to make integrity green.

## 2026-08-08 — Bybit/Binance/LBank source hierarchy is governed by ADR-009
Status: ACTIVE

Evidence: PR #132 merged at exact head `df3b3fa754bfbba93961d13674bf1296c9bc34f9` after `Test`, `NEXUS Build Verification`, and `NEXUS Cloud Fallback` succeeded, mergeability was true, and unresolved review threads were zero. Resulting `main` observed at `7d1ef589310a3f63149ea8a6bb3598a1b0217916`.

Decision: For NEXUS research and paper-trading data architecture, Bybit is the primary market/execution reference, Binance is secondary compatible corroboration/backfill evidence, and LBank is tertiary/research-only. Cross-source data may be reconciled only under explicit semantic compatibility and provenance. No source may be silently relabeled as another exchange; ambiguity, unavailable evidence, open candles, unresolved gaps, checksum/provenance failures, or material disagreement remain fail-closed.

Boundary: This decision authorizes public-data architecture only. It does not authorize live trading, credentials, signing, billing, production deployment, or real financial actions. Implementation remains pending under #131 and must satisfy ADR-009 tests, rollback/recovery, deterministic mapping/manifest contracts, exact-head CI and review gates before merge.

## 2026-08-08 — Source mapping authority now has an executable fail-closed gate
Status: ACTIVE

Evidence: PR #135 merged the ADR-009-aligned Data Backfill & Reconciliation Agent contract at exact head `cfcb397d87dfa22d8b3382c8e7d7b80840cb9668`. PR #136 then merged the source mapping registry, validator and regression suite at exact head `d38185728a58559be13e1efd21ac1a996f2a32b9` after Test, NEXUS Build Verification and NEXUS Cloud Fallback succeeded, mergeability was true, and unresolved review threads were zero. Resulting `main` observed at `005a8c102321121e2e37cf39dc129bd5034ef047`.

Decision: Cross-exchange mapping is deny-by-default. The repository source registry intentionally contains zero approved mappings until instrument/category/timeframe/finality/listing/volume semantics and endpoint contracts are proven. The validator rejects hierarchy changes, silent substitution, live-trading/private-credential authority, unknown fields, ambiguous YAML, invalid UTC/listing semantics, category/role mismatch, duplicate mappings/exchanges, missing Bybit primary evidence and unsupported mappings.

Boundary: This gate does not itself approve Binance/Bybit equivalence, perform network retrieval, mutate datasets, reconcile gaps or authorize live trading. Issue #131 remains open for provenance manifests, evidence-backed mappings, deterministic reconciliation, downstream bypass enforcement and rollback/recovery exercise.

## 2026-08-08 — Architecture contract validation now runs explicitly in Test CI
Status: ACTIVE

Evidence: PR #138 merged at exact head `b2b3e925cce4babf08c630b0629c01eba98ba3c4` after Workflow Permissions Policy, Test, NEXUS Build Verification and NEXUS Cloud Fallback all succeeded, mergeability was true, and unresolved review threads/review submissions were zero. Resulting `main` observed at `4eaadd08c99d4069faa0881707aa8e4a601ee9ac`.

Decision: The existing Ubuntu/Windows/macOS Test workflow must execute `nexus_architecture_validator.py` against the versioned module contract registry before pytest. Validator failure is a delivery blocker and must not be bypassed or weakened to obtain green CI.

Limitation: This proves the validator executes in repository CI; it does not prove independent control-plane protection against a candidate changing the workflow, validator, registry and tests together. Issue #106 remains active and stronger self-authorization claims remain fail-closed.

## 2026-08-08 — One authoritative open Project Memory PR
Status: ACTIVE

Evidence: PR #140 contains the newer repository-owned Project Memory snapshot against current repository evidence; PR #129 is an older continuity snapshot and must not be merged against newer main state.

Decision: PR #140 is the sole authoritative open Project Memory refresh. PR #129 is superseded and must not be merged. Recovery starts from repository Project Memory + STATE + decision log + recovery playbook + exact current PR/CI evidence. A Google Drive object may be treated only as an external backup candidate while #122 is open; presence alone is not recovery evidence and it must not authorize recovery until its versioned contract, freshness, source-SHA/content binding, object identity, no-secrets/privacy checks, replay/substitution rejection and fixed-tuple recovery exercise are verified. Laptop shutdown/offline and internet outage are distinct states and must never be inferred from one another.

Boundary: This consolidation changes continuity metadata only. It grants no signing, production approval, credential, billing, deployment, live-trading or irreversible authority. Drive remains fail-closed and non-authoritative until #122 is satisfied.

## 2026-08-08 — Bounded Binance public Spot adapter merged after replay/window hardening
Status: ACTIVE

Evidence: Review on PR #141 identified that the original exact-head-green implementation trusted the caller interval label and did not prove returned rows belonged to the requested start/end window or a complete deterministic page. The branch was hardened to derive fixed interval duration/grid locally, require explicit request bounds, reject open/incomplete windows, reject oversized single-page requests, bind rows to the requested window, and require the exact expected timestamp set. Regression tests cover wrong granularity, off-grid timestamps, stale/replayed pages, out-of-window substitution, truncated responses and partial-window rejection. On exact head `c6c1fa11edfebbabc1dcfe1992fe6f9c4eebdf2c`, Test, NEXUS Build Verification and NEXUS Cloud Fallback all succeeded, mergeability was true and unresolved review threads were zero. PR #141 then merged, producing `main` `fa5926504e004ba358f14039de0b8a1ab3d85d66`.

Decision: The Binance adapter is approved only as a bounded public Spot retrieval primitive. It proves interval/grid/window/single-page completeness for the supported fixed intervals, but it does not authorize multi-page completeness, source equivalence, real source mappings, reconciliation, dataset mutation or downstream research eligibility. Those remain fail-closed under #131.

Boundary: Public data only; no credentials, persistence, live orders, signing, billing, production deployment or financial action.

## 2026-08-08 — Release recovery validation must observe every main push
Status: ACTIVE

Evidence: Current `main` observed at `87f9e55dd69b76602690d7260fc4d5edca5c1903` has zero combined statuses and no commit-associated workflow evidence on the connected verification surface. `Release Readiness` already subscribes to every `push -> main`, while `Release Recovery` still filters main pushes to recovery-control paths only. Draft PR #144 proposes removing that push path filter without changing its Ubuntu/Windows/macOS matrix or fail-closed tests.

Decision: Production/release claims remain blocked until exact-main evidence is observable on one fixed SHA. A safe prospective remediation is to run the existing Release Recovery gate on every main push so routine direct-main data commits cannot bypass reproducibility/rollback validation by path. PR #144 must remain unmerged until exact-head CI is green, mergeable, review-clean and non-conflicting with newer main.

Boundary: This is CI evidence hardening only. It does not prove reproducible builds, actual rollback, backup/restore, DR, signing, production approval or publisher identity, and it grants no credential, billing, deployment, live-trading or irreversible authority.

## 2026-08-08 — Critical notification marker
Status: ACTIVE

Decision: Any user-facing NEXUS notification that is materially important or requires owner intervention must be prefixed with `🔴`. Routine informational updates that do not require attention should not use this marker. If a critical `🔴` item has not been acknowledged by the owner, the next requested NEXUS report must repeat that item with the same `🔴` marker until it is acknowledged, resolved, or superseded by newer evidence.

Boundary: The marker is presentation/triage metadata only; it does not change severity, authorization, release, production, signing, credential, billing, or financial-action policy.

## 2026-08-24 — Verified integration chain now reaches Mission Control
Status: ACTIVE

Evidence: PRs #954, #955, #956, #957 and #958 merged sequentially. Current `main` is
`e3e03642c40bb0543dd5e6d92290472f7a5d5961`. The merged chain registers and validates
the component graph, keeps the AI Room proposal-only, verifies bounded execution with
producer/verifier separation, connects Supervisor output to Strategy and isolated Paper,
evaluates deterministic performance drift/quarantine, and projects validated closed Paper
trades into a digest-protected Mission Control read model.

Decision: Treat the integration chain through Mission Control as repository-verified.
Do not treat green CI, registration, heartbeat, an unclosed Paper position, or a detached
analytics record as proof of resource use or strategy performance. Remaining acceptance is
the fixed-SHA end-to-end Proof Mission plus evidence that the autonomous-improvement loop
can propose and verify bounded changes without expanding authority.

Boundary: Research/Backtest/Paper only. Live Trading, private exchange adapters,
credentials, signing, billing, deployment, production promotion and self-authorization
remain unavailable.

## 2026-08-25 — Final Proof Mission requires physical Windows execution
Status: SUPERSEDED by the later 2026-08-25 verified-completion decision below

Evidence: PR #959 reconciled Project Memory with the verified integration chain. PR #960
added the fixed-SHA final Proof Mission verifier. PR #961 then corrected the acceptance
contract so a truthful `UNAVAILABLE` or `BLOCKED` Windows declaration remains useful
diagnostic evidence but cannot produce a `VERIFIED` final decision. Current observed
`main` is `ec203f83bf81ca7953ef812e535a9ef23591c3a8`.

Decision: The remaining convergence path is durable evidence, not another architecture
rewrite: assemble Supervisor, Mission-Control, scheduler, resource-utilization, and
canonical Project-Memory evidence on one source SHA; require the Windows laptop to have
an actual task/lease/result/evidence/verifier chain; run the independent verifier; then
persist the verified result. DeepSeek remains optional and must be classified truthfully
as `EXECUTED` or `UNAVAILABLE`.

Boundary: The assembler is data-only and cannot manufacture missing resource use. The
result remains Research/Backtest/Paper-only and grants no Live/L4, private-credential,
signing, billing, deployment, production-promotion, or self-authorization authority.

## 2026-08-25 — Final Proof Mission completed and independently verified on physical Windows
Status: ACTIVE

Evidence: Session `p7-20260825T091334Z-8a56bfb0` was prepared from exact source SHA
`36a3d64f6ce3253b2f9ca76eb594c6afe80e4e9c`. Data-only return PR #966 used head
`822716834f440e9601bc1f4276d72cb8ff486e47` and was closed unmerged as designed. Mission
Queue run `32833291451` independently verified the returned package and published artifact
`nexus-phase7-return-verified-p7-20260825T091334Z-8a56bfb0` (artifact ID `9557615766`,
digest `sha256:113b9b768aeae823c068892b392c959c4a2d32d06d596948eb6c2bf11ba612aa`).
The verifier recorded a real reboot after preparation, internet unavailable before and after
offline execution, `hardware_proof_complete=true`, `core_cloud_chain_complete=true`, 100%
verified progress, Laptop/Internal Agent/Cloud classifications `EXECUTED`, zero-idle overlap,
and DeepSeek truthfully `UNAVAILABLE` with reason `provider_budget_gate_closed`. Paper-only
remained true and live-trading authority false. PR #967 then hardened PowerShell 5.1 session
bookkeeping without changing runner/watchdog state or authority. PR #972 repaired the
wrapper/core regression-test surface; its exact head passed Workflow Permissions Policy,
NEXUS Mission Queue, NEXUS Cloud Fallback, Test, and NEXUS Build Verification before merge.

Decision: The physical-Windows acceptance requirement in the preceding decision is
satisfied and superseded. No further Phase 7 physical proof is required for this acceptance.
Treat the final Proof Mission as completed evidence for the bounded Research/Backtest/Paper
architecture. Provider unavailability is not to be disguised as execution, and subsequent
maintenance must preserve the wrapper/core security, offline, data-only-return, and
producer/verifier separation invariants. Do not reintroduce self-heal/watchdog behavior as
part of this completion bookkeeping.

Boundary: This completion does not grant Live/L4, private exchange credentials, signing,
billing, deployment, production promotion, destructive authority, or self-authorization.
The verified Google Drive continuity mechanism remains secondary-only and must be refreshed
against the final canonical memory snapshot before it is described as current.

## 2026-08-25 — Final Project Memory Drive refresh verified against final Proof snapshot
Status: ACTIVE

Evidence: After PR #973 merged, the durable Google Drive document `NEXUS Project Memory Backup — Durable` was refreshed in place against exact repository source SHA `6d84d1003666cc8fd9bb86f9aea203b459574b54`. Provider revision `3` was read back as a text/plain export of 56,782 bytes with raw SHA-256 `8904567e289d113435b5e32e89f559a018e7435b9acd147c5cc67e3305dcadd4`. All seven canonical Project Memory file contents matched their current Git blob IDs exactly. Privacy scanning returned zero forbidden findings. The verification manifest is Drive object `1TtbOxGPpelKbMYmDFn6_w8x-wwkqHv7X`, with byte SHA-256 `2d7bb0744866a491a41253d20241abcb1892066fecd9abd7e7df05d340b22296` and canonical manifest digest `b9e986f485ad0b8046749a42603ff70144667c963b020fe598c08317ce18342d`. Issue #122 comment `5411422131` records the fixed tuple and adversarial recovery checks.

Decision: Treat the Drive document/revision above as the verified secondary recovery snapshot for the final Proof Mission memory state at source SHA `6d84d1003666cc8fd9bb86f9aea203b459574b54`. Preserve repository Project Memory as primary authority. Future material memory changes must refresh and re-verify the secondary snapshot rather than silently treating this tuple as current forever.

Boundary: Secondary continuity only. This evidence does not authorize production recovery, signing, private credentials, billing, deployment, Live/L4, financial actions, destructive operations, or self-authorization.

## 2026-08-25 — Frozen Bybit candidate entered prospective Paper collection
Status: ACTIVE

Evidence: PR #976 connected the completed Phase 3 task surface to the bounded Bybit strategy-search ladder, and PR #977 made the reviewed v2 search contract event-driven without changing qualification authority. Neighborhood run `32900398896` / artifact `9582995776` qualified the frozen candidate, and derivatives run `32901089264` / artifact `9583168864` qualified it for prospective Paper. PR #978 merged the digest-protected Paper-forward lane for strategy `bybit_btc_eth_regime_consensus_v1`, bound to frozen manifest SHA-256 `2a5486eb1f77ce199cac77d280d59d5fa11fa2bcd4ae8091264f78e21f45c19d`. Its first main run correctly exposed a pre-cutoff empty-window defect. PR #982 fixed that bounded initialization path at exact head `f0abc0131915e60a7c56ecd4899feccc6c7b42dd` after all five required checks succeeded, and squash-merged as `ca2b3f284dd2a6fd910dd25a86e8025ba490fa20`. Main run `32905463932` then succeeded and published artifact `9584635133` with state digest `a30332e039e5a27342018b1be111b901c7a6df2b975234fc282d140cc2a2d283`, status `COLLECTING`, zero completed prospective bars, Paper-only true, Live false, automatic Live promotion false, and private credentials unused.

Decision: Treat Phase 3 as closed and do not reopen it. Treat the separate prospective Paper lane as active evidence collection, not as strategy approval or completion. It must accumulate at least 30 days and 180 completed four-hour bars before a review-required outcome; tampering, engine/manifest drift, invalid public data, or risk-bound violations remain fail-closed. The previously verified Google Drive snapshot at source SHA `6d84d1003666cc8fd9bb86f9aea203b459574b54` is now stale relative to repository memory and must be refreshed and independently re-verified before being described as current.

Boundary: Research/Backtest/Paper only. No exchange orders, private credentials, Live/L4, signing, billing, deployment, production promotion, destructive authority, or self-authorization.

## 2026-08-26 — Regime selector and replay-verified Paper runtime merged without reopening completed phases
Status: ACTIVE

Evidence: PR #987 exact head `bb85fd50f4a5b25f2d3dd26d9bb551a30e41c96c`
passed Workflow Permissions Policy run `33004356684`, NEXUS Cloud Fallback run
`33004356628`, Test run `33004356620`, and NEXUS Build Verification run
`33004356605`, then squash-merged as main SHA
`f9e354d9503b7123583ce1d1bfbdba26202ac238`. The merged selector requires canonical
`15m`, `1h`, and `4h` context, validates alignment and freshness, and fails closed on
stale, future, incomplete, or inconsistent evidence. The runtime binds each proposal to
the selected allocation, independently replays Deterministic Risk and the full isolated
Paper event chain, validates the terminal portfolio, and persists digest-bound append-only
evidence. The complete local suite at the exact PR tree reported 1,785 passed, 15 skipped,
and 78 subtests passed.

Decision: Treat this as a bounded maintenance extension of the already completed Phase 3
and Phase 7 acceptance, not as either phase reopening. Runtime performance feedback may
affect only the next selector cycle and must be derived from independently verified
Supervisor, Paper-performance, and runtime evidence on one source SHA. It may preserve,
haircut, or remove a candidate from the next cycle; it may not rewrite the active runtime
or promote a strategy. PR #988 implements and registers that bounded bridge with
digest-bound append-only output and fail-closed cross-SHA, missing-family, and tamper
checks.

Boundary: Research/Backtest/Paper only. Live Trading, automatic promotion, private exchange
credentials, signing, billing, deployment, production promotion, destructive authority,
and self-authorization remain unavailable. The completed physical Windows proof is not
repeated for this maintenance change; its security and producer/verifier invariants remain
mandatory.

## 2026-08-26 — Secondary Drive snapshot refreshed after verified regime-drift integration
Status: ACTIVE

Evidence: PR #988 squash-merged the bounded regime Runtime drift bridge as exact main SHA
`028715b9f99bd7107b3ff53b03e432d42eccfbdb`; its four PR workflow groups and all nine
main-push workflow groups succeeded. A new canonical seven-file snapshot from that exact
SHA was stored as private Google Docs object
`1HjHjzM1o90YXfMc6cNKyuW5qQGxnE6MpiIPr_U2EFxw`, revision `2`, named
`NEXUS Project Memory Backup — Durable — 2026-08-26 — 028715b9`. Provider text/plain
readback is 67,094 bytes with SHA-256
`6a61f1c1b6e29f2ea334b9c8042392f525440002615b5b128adfefdfeb73f8cb`; its JSON equals
the 67,078-byte canonical snapshot with SHA-256
`86c8e856bb65374a428cca87c85bf2830932211b09bcf9a8e386e75fc5de3abe`.
The 2,109-byte manifest is private Drive object
`1ofVzvRxM0VjKOYh6zHeT6eAlMmAZi6vP`, byte SHA-256
`da47437e639a61be01844c03a103a7abee9050a92730e0792c27f9ddfb5c5d45`, and manifest
digest `d94540752434453f90154718018411971422b409ddaecbd59dac3d52fcb4afac`.
Privacy findings were zero. Object, revision, name, source, content, and stale-replay
substitutions all failed closed. Older Drive objects remain preserved as legacy evidence;
stale PR #986 was closed unmerged.

The separate prospective Paper gate also advanced without changing authority: Issue #984,
run `32932158365`, and artifact `9593583528` record the first completed four-hour bar,
state digest `a0e1ca932c5504ee08ed1985cdfa894dc5aaa77aad0d5c0176aacef441cf09c0`,
status `COLLECTING`, zero orders/fills, and `1 / 180` completed bars. PR #990 records the
current Drive tuple and this already-verified Paper progress together; closed PR #989 is
not repository evidence.

Decision: Treat this fixed tuple as the current secondary Project Memory recovery
candidate for the direct integration child of source SHA `028715b9`. Repository Project
Memory remains authoritative. A later material memory change must mark this tuple stale
until another exact provider readback and independent verification succeeds.

Boundary: Secondary continuity only. This does not authorize Production/Live/L4,
credentials, signing, billing, deployment, financial action, destructive operations,
watchdog/self-heal, or self-authorization.

## 2026-09-09 — Exact-source artifact relay replaces WSL Git transport for Multi-Pair proof
Status: ACTIVE

Evidence: PR #1411 moved fresh runtime acquisition onto the physical Bybit plane. PR #1412 temporarily demonstrated artifact persistence with Node20, then PR #1413 superseded it with a Node-free bounded job-output relay and hosted Node24 artifact persistence. Exact-main run `34372474946` proved that relay but exposed a redundant requalification Git fetch timeout. PR #1414 removed the third fetch; run `34380229055` then proved the first WSL Git fetch was itself a systemic transport blocker. PR #1415 replaced all physical Git fetches with a hosted exact-commit source artifact bound by current-run/main identity, GitHub outer digest, inner archive digest, commit marker, bounded sizes, safe paths and regular-file-only extraction. Run `34384105378` verified the source restore but timed out while downloading the 79MB wheelhouse. PR #1416 added shared cache reuse only after deterministic repack reproduces the exact hosted digest, the repository lock matches, wheels exist and no symlink is present. Exact-main run `34392341610` then completed all seven jobs on first attempt, with exact source restore PASS, verified wheelhouse cache HIT, physical fresh runtime snapshot digest `7bda78b0159b8eb514c0183c08b8cbae6d7bd3b91f767ebb02cba7429224b4c9`, requalification `NO_WORK`, and proof artifact `10120770458` / `sha256:87401cec0c1a129691edb7b83f20b8d319406c8a3320dab2e33823ac53edde97`.

Decision: WSL jobs in this Multi-Pair proof must not depend on JavaScript actions or Git network transport. Exact source and runtime evidence cross trust boundaries only through bounded digest-pinned handoffs, and a persistent dependency cache is usable only after independent deterministic reconstruction proves exact content and lock identity. Failed-job retry is not a substitute for architecture when same-run ephemeral state has been deleted.

Correction and resolution: scheduled Paper runs `34384929765` and `34395196081` reached a verification-valid 8/12 `WAITING_FOR_FRESH_CELLS` snapshot, but the workflow incorrectly imposed the 12/12 `PAPER_LOOP_ACTIVE` threshold on that separate waiting state. Freshness is source-SHA-bound; immediately after a main SHA change, the four `hour4` cells correctly stay `SKIPPED_NO_NEW_BAR` until the next natural four-hour boundary while the eight `minute15`/`hour1` cells advance. HTTP 403 endpoint diagnostics were fallback observations, not the root cause of the deterministic four-cell shortfall. PR #1418 made the independent workflow verifier accept only strict engine-verified waiting snapshots below 12, with waiting mission truth and all downstream operational flags false, while preserving exact 12/12 for active status. Exact-main run `34397395277` then succeeded at 8/12 and persisted verified state artifact `10122430632` / `sha256:d18e52bc11c56cba6d4332c9b3681bf54b95478572bdeb8deafbe7a33f45cad6`. Persisting a complete verification-valid waiting snapshot is allowed; fabricating cells, relabeling waiting as active, silent exchange substitution, or weakening deterministic gates remains forbidden.

Boundary: Research/Backtest/Paper only. No private credentials, real exchange orders, Live/L4, signing, deployment, automatic strategy promotion, Issue #984 mutation, destructive authority or self-authorization.

## 2026-09-09 — Strategy Factory replay transport is semantic, and v7 stops at human review
Status: ACTIVE

Evidence: PR #1421 registered Multi-Pair Discovery v2 as the eighth reviewed Strategy Factory stage. A subsequent rotation exposed that seven legacy search workflows and the Demo lifecycle bridge still depended on expired fixed artifact ID `8867026863`, which returned HTTP 410. PR #1422 repaired the lifecycle bridge, and PR #1424 applied the same manifest-bound replay-v2 selection contract across the seven legacy Strategy Factory workflows. Exact-main `50ac6ea8a331c08dca3e8be184ed0717380ff7f6` runs `34404429298`, `34404244591`, `34404244665`, `34404358221`, `34404651563`, `34404244680`, and `34404548937` succeeded. Neighborhood v7 artifact `10125093054` passed frozen-strategy and parameter-plateau validation with 29 dual-profile passers, while `automatic_paper_forward_started=false`.

Decision: Rotating GitHub Actions artifacts must be discovered from an unexpired prefix-matching set and accepted only after exact filename, delivery-manifest, zip, embedded-manifest, and canonical semantic-dataset identity validation. Never pin a rotating artifact ID as durable transport. An optional operator-supplied artifact ID is only a candidate filter and does not weaken validation. Treat the neighborhood-v7 result as eligible for independent human review only; it grants no automatic derivatives validation, prospective Paper-forward admission, candidate promotion, or Issue #984 mutation.

Boundary: Research/Backtest/Paper only. Deterministic Risk remains final. Live/L4, private credentials, real exchange orders, signing, deployment, production promotion, destructive authority, and self-authorization remain unavailable.

## 2026-09-09 — Isolated feedback jobs provision their own locked verifier runtime
Status: ACTIVE

Evidence: exact-main Multi-Pair Paper feedback run `34412163303` passed exact-SHA producer resolution and digest-bound artifact restore, then failed closed with `ModuleNotFoundError: No module named 'pandas'` while importing the official Paper snapshot verifier. The contract-test job had installed development dependencies, but GitHub Actions jobs are isolated. PR #1430 added pinned Python 3.12, `requirements.lock`, `pip check`, and ordering regression coverage to `link-exact-boundary-feedback`. All exact-head checks passed. On source `21af398b9e73896f98c792a99230cf1562f7a04b`, Paper run `34413401197` and seven-job Multi-Pair run `34413429714` succeeded; automatic feedback run `34414723066` then passed dependency provisioning, exact-SHA pair resolution and artifact binding before returning the expected `NO_OP_NOT_ELIGIBLE` at 4/12 fresh Paper cells.

Decision: every isolated job that imports a runtime verifier must provision and check the repository's locked runtime dependencies in that job before the import. Do not weaken artifact or snapshot verification to avoid provisioning. Treat `NO_OP_NOT_ELIGIBLE` as a successful fail-closed boundary decision when exact evidence is valid but the natural 12-cell health condition is false; do not manufacture eligibility, emit a feedback artifact, or promote state.

Boundary: Research/Backtest/Paper evidence linking only. No Candidate/Paper promotion, Issue #984 mutation, Live/L4 authority, private credentials, real exchange orders, signing, deployment, destructive authority, automatic strategy promotion, or self-authorization.


## 2026-09-25 — Keep Paper gate time-based after 180/180 and bind desktop UI to exact-main physical evidence
Status: ACTIVE

Evidence: PR #1803 merged as main `804a81119cf224de3397aa0a88fca75d18b25126` after exact-head cross-platform and security/control-plane checks passed. Exact-main Build Verification run `36087959492` produced persistent Windows artifact `10844033352`; physical fastpath run `36088426787` installed, smoke-tested, activated, and physically verified it on `NEXUS-LOCAL-RUNNER` / `DESKTOP-1R1081M`. The active build is `5.1.0-804a8111`; runtime Mission Control reports `clean_install_idle`; Paper is active; Live authority and live orders remain false. Separately, prospective producer run `36078163210` reached `180/180` bars with state digest `0d00b8bae995e468d19410724729078d3fa59c56cc5e20a3b557ad02cbdd5eb1` and last execution `2026-09-24T20:00:00Z`.

Decision: Treat 180/180 as satisfying only the bar-count threshold. Do not declare #984 complete until the immutable 30-day elapsed-time condition is represented by a genuine newly closed four-hour observation and the canonical state reaches a valid terminal status. The next `2026-09-25T00:00:00Z` observation is eligible only after its four-hour interval closes after `04:00:00Z`. Preserve exact-source/digest binding for desktop installs and token-aware fail-closed UI status semantics; do not repeat a physical install for non-material main drift.

Boundary: Research/Backtest/Paper only. No synthetic prospective observation, automatic Live promotion, Live/L4 authority, private exchange credentials, real orders, withdrawals, signing, deployment, production promotion, or self-authorization.

## 2026-09-25 — Final prospective Paper gate quarantined; failed candidate remains non-promotable
Status: ACTIVE

Evidence: canonical run `36093393527` on exact main `77d23868ded3cccc291db2d8b28b6ee4030e8b00` advanced the immutable Paper chain to 181 completed four-hour bars through `2026-09-25T00:00:00Z`. Final status is `QUARANTINED` / `paper_forward_failed_no_promotion`; artifact `10846114796` has digest `sha256:369e2fdaa112de3d47d6baf1fc7b782a5201db50e5f4922266d0c2522f47807f`, state digest `a936fe3f21122c1fad1bce3721d2780d0af50b1879c0a28471379c919bb125cd`, and runtime attestation digest `4cda2c88974182d1c3825fd6c686e584379750f44262da7dc8fa1bf71ca233d5`. Independent reporter run `36093483606` passed and published the terminal checkpoint. Both profiles failed only the locked minimum fill-count criterion: 3 fills versus required 4.

Decision: close #984 as `not_planned` because the frozen candidate completed its prospective gate and failed closed. Do not relax the fill-count threshold, reinterpret quarantine as success, or promote this candidate. Continue bounded Strategy Factory / multi-timeframe / multi-pair discovery toward a new Paper candidate under the existing holdout, stress and Deterministic Risk gates.

Boundary: Research/Backtest/Paper only. Live/L4, private exchange credentials, real orders, withdrawals, signing, deployment, production promotion and automatic strategy promotion remain unavailable.
## 2026-09-25 — Source-bound research fills and no-candidate exhaustion after execution repair
Status: ACTIVE

Evidence: PRs #1813, #1815 and #1816 merged only after exact-head checks, and the Lenovo regression suites passed. Old real MTF main run `36101958735` reproduced an unexecutable-dust zero-equity crash. Corrected exact-main run `36103201556` completed under source `6e1b27eb0f017e71844e5f0408b0355e93f392ef`; its verified evidence artifacts `10850451545` and `10850546396` certify 0 base/0 refined proposals in the exact corrected static search neighborhood. Separate corrected historical v2 main run `36102660134` produced artifact `10850490620`, failed both locked profiles and explicitly refused promotion.

Decision: Historical strategy fill counts, rankings, returns and candidate identities produced by the previous fee-funded rebalance executors are not interchangeable with new-source corrected backtests. Keep exact source/dataset/artifact provenance and the independent locked holdout boundary. The exhausted historical MTF search does not justify a repeated identical run or artificial extra trades. Register any new economic/low-turnover hypothesis before testing it, reserve genuinely uninspected future data for independent challenge, and admit any resulting strategy to a *new* prospective Paper window only after the existing human-review/Deterministic Risk boundaries. Do not touch the terminal failed #984 candidate or lower its frozen criteria.

Boundary: Research/Backtest/Paper only. Live/L4, real exchange orders, private credentials, production/deployment, withdrawal, signing and automatic strategy promotion remain disabled. Desktop GUI provenance remains its separately verified installed `77d23868` build, not the current repository documentation or research SHA.


## 2026-11-28 — Temporarily suspend previous strategies and prioritize gold Paper qualification
Status: ACTIVE. Owner direction, #2865. MR40 research Paper stopped with zero fills and unchanged journal. Other strategy entry suspension is not fully verified; exit/position management must be preserved. Gold candidate remains on research HOLD until independent QA, broker economics, FX execution and deterministic risk gates pass. Retain existing results; do not repeat the 991 recorded-trade checks or unchanged historical screening. Additional August holdout replay and verifier frozen (receipt SHA256 a6fb7c7e455ebe915fe763bd80d9455887fe3cc6d0107df1420cb940504fdff3); inspect current archive/receipt before resuming. No promotion or Live authority change. Keep private strategy material and machine-specific data outside public GitHub.
