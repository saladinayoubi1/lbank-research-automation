# FX/M5 Paper integration contract — proposed, not approved

Issue #2865; first research implementation PR #2885. This document is a review input, not a source registry, Risk policy, or deployment authorization.

## Admission boundary

Existing `deterministic_risk.evaluate_risk`, `paper_event_store` v1 and crypto source registry remain unchanged. The current USD-equivalent maximum 1x notional exposure rejects the historical XAUUSD entries even when hypothetical eligibility is supplied. M5 is unsupported in the existing event schema. Neither a renamed timeframe, fractional unit representation nor a margin-valued fake notional is acceptable.

The research bridge binds a closed M5 bar, first quote observing closure, first distinct subsequent entry quote, exact lots/contract units, costs, exit lifecycle, and the actual unchanged legacy Risk decision. Its replayable receipt explicitly denies Paper/Live authority. Its digest and successful replay are integrity evidence, not independent approval.

## Proposed versioned FX contract

| Dimension | Required semantics |
|---|---|
| Identity | exact reviewed source, account/server class, native symbol, canonical instrument, currency USD; no silent cross-provider substitution |
| Time | source UTC milliseconds, monotonic sequence, receive UTC timestamps; closed M5 bar grid (300000 ms), no quote before observation, freshness/gap/session controls |
| Quantity | lots, lot step/min/max, contract units per lot; exact decimals; contract units = lots × contract multiplier |
| Price | bid/ask and tick-size grid; stop/target/limit on actual execution-price grid; no inferred spread |
| Exposure | absolute USD notional = units × entry price; margin is a distinct liability, never notional or equity |
| Costs | reviewed roundtrip commission, adverse slippage/gap reserve, margin and stop-out rules, currency/financing, no default zero |
| Risk | versioned FX policy bound to approved account terms; independently enforced notional, margin, planned loss, daily loss, drawdown, duplicate, freshness, session, kill and circuit gates; final deterministic Risk authority |
| Events | versioned FX schema explicitly recognizing minute5, contract quantities and settlement currency, causality, ordered fills, partial conservation, realized net, digest chain |
| Writer | single canonical Paper writer with atomic append/restart replay, idempotency and risk-authority binding; no separate active research writer |
| Authority | approved source + validated strategy + independent QA + qualification + reviewed FX risk/event integration + explicit Demo admission; no live orders |

## Risk policy acceptance

Do not weaken the v1 crypto policy or implement an FX bypass. A proposed v2 policy must explicitly distinguish max absolute notional multiple, aggregate notional, required/free margin, and maximum planned stop loss including costs. Reuse/review the common risk gate semantics; a new policy must deny stale or future data, unqualified strategy, missing metadata, duplicate signals, closed session, kill switch or any open circuit, daily loss/drawdown breach. No automatic policy selected from broker marketing figures. Realized losses can exceed a planned stop under gaps and must be reflected, not capped in accounting.

## Prospective source acceptance

The Exness historical archive is useful for research but is not a confirmed current Demo feed. Dukascopy historical data and demo realtime data can differ; raw archive retrieval is not proof of stream eligibility. Do not assume a commodity price scaling factor. Require a verified quote source with documented symbol/precision, source vs received timestamps, access permission, freshness, missing/duplicate/sequence handling and independently tested completeness. No account credentials or order endpoint required in this research branch.

## Review gates

1. Independently inspect exact source and unit tests, including non-authorizing M5 receipt bridge.
2. Review proposed FX Risk and event schema semantics before changing v1 components. Prove unchanged crypto tests and reject unauthorized FX activation.
3. Verify prospective read-only source and account-specific instrument/margin/fees; freeze before forward evidence.
4. Run independent forward qualification and end-to-end restart/ledger proof. Any failed gate remains HOLD.

No current implementation is claimed to satisfy prospective feed, final FX Risk integration, runtime event store or actual Demo admission.
