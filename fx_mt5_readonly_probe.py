"""Read-only MT5 demo connection preflight; never an approved price feed.

Accepts an already initialized local API object. No initialization, login,
credential handling, order methods, symbol selection, or file writes.
Only a fresh snapshot; never evidence of complete prospective tick capture.
"""
from __future__ import annotations
from decimal import Decimal
from dataclasses import dataclass, asdict
from fx_tick_research import require, dec, integer, ident, digest, FXContractError
import hashlib
import json


@dataclass(frozen=True)
class SourceExpectation:
    server: str
    native_symbol: str
    max_age_ms: int
    max_probe_ms: int

    def __post_init__(self):
        ident(self.server,"expected demo server")
        ident(self.native_symbol,"expected native symbol")
        integer(self.max_age_ms,"max quote age",1)
        integer(self.max_probe_ms,"max probe duration",1)
        require(self.max_age_ms<=60_000 and self.max_probe_ms<=10_000,"unbounded probe")


def _attr(obj,name):
    require(obj is not None and hasattr(obj,name),"missing MT5 field: "+name)
    return getattr(obj,name)


def _number(obj,name,positive=True):
    # MT5 Python metadata uses floats. Decimal conversion at the API boundary
    # is explicit; execution contract later requires reviewed exact grid/terms.
    return dec(str(_attr(obj,name)),name,positive)


def _context(api,expected):
    t=api.terminal_info();a=api.account_info()
    require(_attr(t,"connected") is True,"terminal disconnected")
    require(_attr(t,"trade_allowed") is False and _attr(t,"tradeapi_disabled") is True,
            "terminal must disable trading and external Python trading API")
    require(_attr(a,"trade_mode")==api.ACCOUNT_TRADE_MODE_DEMO,"demo account required")
    require(_attr(a,"trade_allowed") is False and _attr(a,"trade_expert") is False,
            "read-only demo account required")
    require(_attr(a,"server")==expected.server,"unexpected server")
    require(_attr(a,"currency")=="USD","USD account required")
    # Account identity checked only in process; never emitted or hashed.
    return (_attr(a,"login"),_attr(a,"server"),_attr(a,"trade_mode"))


def probe(api,expected:SourceExpectation,*,utc_now_ms):
    require(isinstance(expected,SourceExpectation),"missing reviewed source expectation")
    start=integer(utc_now_ms(),"receive clock")
    before=_context(api,expected)
    symbol=api.symbol_info(expected.native_symbol)
    require(_attr(symbol,"name")==expected.native_symbol,"native symbol mismatch")
    require(_attr(symbol,"currency_base")=="XAU" and _attr(symbol,"currency_profit")=="USD",
            "not USD-quoted gold")
    require(_attr(symbol,"visible") is True,"symbol must be manually visible")
    step=_number(symbol,"trade_tick_size");contract=_number(symbol,"trade_contract_size")
    minimum=_number(symbol,"volume_min");maximum=_number(symbol,"volume_max");lotstep=_number(symbol,"volume_step")
    require(minimum<=maximum and minimum%lotstep==0 and maximum%lotstep==0,"invalid lot grid")
    tick=api.symbol_info_tick(expected.native_symbol)
    stamp=integer(_attr(tick,"time_msc"),"source tick time")
    bid=_number(tick,"bid");ask=_number(tick,"ask")
    require(bid<=ask and bid%step==0 and ask%step==0,"invalid quote or price grid")
    after=_context(api,expected)
    received=integer(utc_now_ms(),"receive clock")
    require(before==after,"account context changed")
    require(0<=received-start<=expected.max_probe_ms,"clock regression or probe duration exceeded")
    require(0<=received-stamp<=expected.max_age_ms,"stale or future quote")
    core={"schema":"nexus.fx-mt5-readonly-source-probe.v1",
          "status":"FRESH_READONLY_DEMO_SNAPSHOT_ONLY",
          "server":expected.server,"native_symbol":expected.native_symbol,
          "currency":"USD","base_currency":"XAU","bid":str(bid),"ask":str(ask),
          "source_ms":stamp,"received_ms":received,"age_ms":received-stamp,
          "price_step":str(step),"contract_units_per_lot":str(contract),
          "min_lot":str(minimum),"max_lot":str(maximum),"lot_step":str(lotstep),
          "read_only":True,"source_approved":False,"stream_completeness_verified":False,
          "financing_verified":False,"paper_execution_authority":False}
    core["receipt_digest"]=hashlib.sha256(json.dumps(core,sort_keys=True,separators=(",",":")).encode()).hexdigest()
    return core
