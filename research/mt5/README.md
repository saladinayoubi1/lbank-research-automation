# Frozen Bollinger Reentry MT5 research EA

Independent from NEXUS runtime and VPS. User request: direct MT5 implementation. No network API, account credentials, order methods, real or broker-demo trades. The EA fails initialization outside the Strategy Tester. A virtual USD ledger preserves the frozen strategy's assumed execution model, not the broker's native trade statistics.

- XAUUSD M5 BID candles constructed from ticks; population standard deviation 20, reentry across ±2, closed-bar observation followed by strictly later timestamp; stop distance ceil(1.5 × SMA(TR14) × 100)/100; target 2R.
- USD 500 continuous account; planned 1% risk; 100 oz/lot, 0.01 lot step and min; integer ounces, cap 1000; modeled adverse USD 0.01/oz entry and stop/flat, USD 0.07/oz roundtrip, 1% margin, 20% stop-out. These are historical assumptions, NOT verified account terms.
- UTC session 06:00–18:00, entry cutoff 17:30, flatten 17:55. Require explicit fixed server-to-UTC offset; cannot silently infer historical DST from TimeGMT in tester.
- Complete 144-bar sessions; first/last coverage and gaps at most 60 s. Day ledger committed only after historical session quality passes. Invalid days roll back; this retrospective admission cannot be used to claim prospective performance. Missing complete days cannot be inferred from quotes and require an independent date manifest.
- Real ticks recommended and mandatory for parity assessment; tester EA cannot reliably detect actual tick mode or substituted generated ticks. Review input/source coverage independently. Native MT5 account statistics stay unchanged; use the EA's unique CSV summary and ledger in Common Files.
- SelfTestOnly exercises deterministic entry/stop/target/risk calculations inside tester. Requires actual tester start to execute; compilation alone is not runtime verification.
- No promotion, independent QA, approved prospective source, or actual demo orders claimed. Do not attach to a live chart. Preserve installed NEXUS and journals.
