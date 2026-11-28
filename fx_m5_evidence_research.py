"""M5 FX research evidence bridge for the canonical Paper event contract.

This versioned evidence schema is NOT a Paper event, registry approval,
execution authority, persistent runtime writer, or alternative Risk authority.
A future reviewed adapter must translate it into an approved FX Paper schema;
the legacy v1 event contract is intentionally unchanged.
"""
from __future__ import annotations

from dataclasses import asdict, dataclass
from decimal import Decimal
from hashlib import sha256
import json
from typing import Any

from fx_tick_research import Tape, Intent, Target, SessionProtectionTerms, execute, protect, require, dec, digest, ident, integer
from fx_tick_finance_research import ResearchTerms, assess_entry
from deterministic_risk import evaluate_risk

SCHEMA = "nexus.fx-m5-research-receipt.v1"
GENESIS = "0"*64
BAR_MS = 300_000


def canonical(value):
    return json.dumps(value, sort_keys=True,separators=(",",":"),allow_nan=False)


def hash_obj(value):
    return sha256(canonical(value).encode("utf-8")).hexdigest()


def plain(value):
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, tuple):
        return [plain(x) for x in value]
    if isinstance(value,dict):
        return {k:plain(v) for k,v in value.items()}
    return value


@dataclass(frozen=True)
class M5Intent:
    signal_id: str
    strategy_id: str
    strategy_version: str
    closed_bar_ms: int
    observed_ms: int
    expires_ms: int
    side: str
    lots: Decimal
    stop: Decimal
    target: Decimal

    def __post_init__(self):
        for name in ("signal_id","strategy_id","strategy_version"):
            ident(getattr(self,name),name)
        for name in ("closed_bar_ms","observed_ms","expires_ms"):
            integer(getattr(self,name),name)
        require(self.closed_bar_ms%BAR_MS==0,"M5 close must align to UTC grid")
        require(self.closed_bar_ms<=self.observed_ms<self.expires_ms,"invalid observation chronology")
        require(self.side in ("buy","sell"),"invalid side")
        for name in ("lots","stop","target"):
            object.__setattr__(self,name,dec(getattr(self,name),name,True))


def build_receipt(tape: Tape, signal: M5Intent, terms: ResearchTerms,
                  session: SessionProtectionTerms, *, sequence: int,
                  previous_digest: str, risk_signal: dict, risk_state: dict,
                  risk_policy: dict, evaluated_at: str, free_margin,
                  aggregate_notional):
    """Pure historical candidate replay plus real unchanged Risk evaluation.

    All quantities in the existing Risk signal must be actual contract units,
    never lots or margin masquerading as units. Research evaluation remains
    nonauthorizing even when legacy Risk happens to allow a signal.
    """
    integer(sequence,"receipt sequence",1);digest(previous_digest)
    require((sequence==1)==(previous_digest==GENESIS),"invalid chain genesis")
    require(isinstance(signal,M5Intent),"invalid signal")
    require(isinstance(terms,ResearchTerms) and isinstance(session,SessionProtectionTerms),"missing explicit terms")
    require(tape.start_ms<=signal.closed_bar_ms<tape.end_ms,"M5 close outside tape")
    require(any(t.ms==signal.observed_ms for t in tape.ticks),"observation quote absent")
    first=next((t for t in tape.ticks if t.ms>=signal.closed_bar_ms),None)
    require(first is not None and first.ms==signal.observed_ms,"not first observed bar close")
    require(signal.expires_ms<=session.session_flat_ms,"entry window overlaps flatten")
    require(terms.margin_fraction==session.margin_fraction and terms.stopout_fraction==session.stopout_fraction,
            "inconsistent financing assumptions")
    i=tape.instrument
    i.lots(signal.lots);i.price(signal.stop);i.price(signal.target)
    entry=execute(tape,Intent(signal.signal_id,signal.side,"market",signal.lots,signal.observed_ms,signal.expires_ms,0))
    require(entry.status=="FILLED" and entry.fill is not None,"no eligible execution quote")
    f=entry.fill
    q=next(t for t in tape.ticks if t.seq==f.seq)
    require((signal.stop<f.price<signal.target) if signal.side=="buy" else
            (signal.target<f.price<signal.stop),"invalid protective prices")
    require(risk_signal.get("signal_id")==signal.signal_id and
            risk_signal.get("strategy_id")==signal.strategy_id and
            risk_signal.get("strategy_version")==signal.strategy_version and
            risk_signal.get("symbol")==i.symbol and risk_signal.get("timeframe")=="minute5" and
            risk_signal.get("side")==("long" if signal.side=="buy" else "short"),"risk identity mismatch")
    require(dec(risk_signal.get("quantity"),"risk contract units",True)==signal.lots*i.contract_units_per_lot,
            "risk quantity must be actual contract units")
    for key,want in (("reference_price",f.price),("stop_price",signal.stop),("target_price",signal.target)):
        require(dec(risk_signal.get(key),key,True)==want,"risk price mismatch")
    require(dec(risk_state.get("equity"),"risk equity",True)==session.equity_before_entry,"risk equity mismatch")
    require(dec(risk_state.get("current_exposure"),"risk exposure")==dec(aggregate_notional,"aggregate"),
            "risk exposure mismatch")
    # Historical observed quote time is the reference for freshness, not wall time.
    from datetime import datetime, timezone
    from deterministic_risk import _utc
    from datetime import timedelta
    epoch=datetime(1970,1,1,tzinfo=timezone.utc)
    require(_utc(risk_signal.get("source_timestamp"),"source")==epoch+timedelta(milliseconds=signal.observed_ms),
            "risk source timestamp mismatch")
    require(_utc(evaluated_at,"evaluation")==epoch+timedelta(milliseconds=f.ms),
            "risk evaluation timestamp mismatch")
    legacy=evaluate_risk(risk_signal,risk_state,risk_policy,evaluated_at=evaluated_at)
    economic=assess_entry(i,terms,side=signal.side,lots=signal.lots,bid=q.bid,ask=q.ask,
                         stop=signal.stop,equity=session.equity_before_entry,
                         free_margin=free_margin,aggregate_notional=aggregate_notional)
    protection=protect(tape,f,signal.stop,(Target(signal.target,signal.lots),),session_terms=session)
    core=dict(schema=SCHEMA,scope="historical_research_only",sequence=sequence,
              previous_digest=previous_digest,source_raw_sha256=tape.raw_sha256,
              source_normalized_sha256=tape.normalized_sha256,
              instrument=plain(asdict(i)),signal=plain(asdict(signal)),
              terms=plain(asdict(terms)),session=plain(asdict(session)),
              risk_input_digest=hash_obj(dict(signal=risk_signal,state=risk_state,policy=risk_policy,evaluated_at=evaluated_at,free_margin=str(dec(free_margin,"free margin")),aggregate_notional=str(dec(aggregate_notional,"aggregate notional")))),
              existing_risk=plain(asdict(legacy)),economics=plain(asdict(economic)),
              entry=plain(asdict(f)),protection=plain(asdict(protection)),
              currency="USD",quantity_unit="lot",contract_unit="instrument_base_unit",
              paper_execution_authority=False,live_execution_authority=False)
    return dict(core,receipt_digest=hash_obj(core))


def verify_chain(receipts, contexts):
    """Rebuild every receipt from immutable quote and risk inputs.

    No filesystem writing. The caller must supply the exact expected contexts
    from a reviewed evidence source. Self-rehashed altered receipts fail replay.
    """
    require(isinstance(receipts,tuple) and isinstance(contexts,tuple) and
            0<len(receipts)==len(contexts)<=100_000,"invalid evidence collection")
    prev=GENESIS;seen=set();last_exit=-1;cash=None;identity=None
    for seq,(stored,context) in enumerate(zip(receipts,contexts),1):
        require(isinstance(stored,dict) and isinstance(context,dict),"invalid evidence item")
        rebuilt=build_receipt(sequence=seq,previous_digest=prev,**context)
        require(stored==rebuilt,"research receipt replay mismatch")
        signal=stored["signal"]["signal_id"]
        require(signal not in seen,"duplicate signal")
        require(stored["entry"]["ms"]>last_exit,"overlap or nonchronological entry")
        exits=stored["protection"]["exits"]
        require(bool(exits) and stored["protection"]["status"]=="CLOSED","unclosed receipt")
        start=dec(stored["session"]["equity_before_entry"],"opening equity",True)
        lane=(stored["instrument"],stored["signal"]["strategy_id"],stored["signal"]["strategy_version"],stored["terms"])
        require(identity is None or lane==identity,"mixed instrument/strategy/terms in chain")
        require(cash is None or start==cash,"continuous equity mismatch")
        cash=start+Decimal(stored["protection"]["realized_net"]);identity=lane
        seen.add(signal);last_exit=exits[-1]["ms"];prev=stored["receipt_digest"]
    return dict(status="VERIFIED_RESEARCH_EVIDENCE_ONLY",count=len(receipts),tail_digest=prev,
                paper_execution_authority=False,live_execution_authority=False)
