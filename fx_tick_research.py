"""Research-only FX tick contract. No network, account writer or trading authority.

Prices and quantities are exact Decimal units; quantity is lots. A manifest is
an externally reviewed source/coverage binding, not an authorization to trade.
Quoted liquidity is NOT verified. Market/stop fill at the adverse quote plus
explicit slippage; limit fills at the limit on first eligible touch. A gap in
the supplied sequence or coverage fails closed, including for open protection.
"""
from __future__ import annotations

from dataclasses import dataclass
from decimal import Decimal
from hashlib import sha256
import json
import re


class FXContractError(ValueError):
    pass


def require(ok, message):
    if not ok:
        raise FXContractError(message)


def dec(value, name, positive=False):
    require(isinstance(value, (str, Decimal, int)) and not isinstance(value, bool),
            name + ": exact decimal required")
    try:
        d = Decimal(value)
    except ArithmeticError as exc:
        raise FXContractError(name + ": invalid decimal") from exc
    require(d.is_finite() and (d > 0 if positive else d >= 0), name + ": invalid value")
    return d


def integer(v, name, minimum=0):
    require(type(v) is int and v >= minimum, name + ": invalid integer")
    return v


def ident(v, name):
    require(isinstance(v, str) and 0 < len(v) <= 128, name + ": invalid identifier")
    return v


def digest(v):
    require(isinstance(v, str) and re.fullmatch(r"[0-9a-f]{64}", v) is not None,
            "invalid source digest")
    return v


@dataclass(frozen=True)
class Instrument:
    symbol: str
    source: str
    price_step: Decimal
    contract_units_per_lot: Decimal
    min_lot: Decimal
    lot_step: Decimal
    max_lot: Decimal
    fee_per_lot_side: Decimal
    slippage_per_unit: Decimal

    def __post_init__(self):
        ident(self.symbol, "symbol")
        ident(self.source, "source")
        for field in ("price_step", "contract_units_per_lot", "min_lot", "lot_step", "max_lot",
                      "fee_per_lot_side", "slippage_per_unit"):
            object.__setattr__(self, field, dec(getattr(self, field), field,
                field not in ("fee_per_lot_side", "slippage_per_unit")))
        require(self.min_lot <= self.max_lot and self.min_lot % self.lot_step == 0
                and self.max_lot % self.lot_step == 0, "invalid lot bounds")
        require(self.slippage_per_unit % self.price_step == 0, "unaligned slippage")

    def lots(self, v):
        v = dec(v, "lots", True)
        require(self.min_lot <= v <= self.max_lot and v % self.lot_step == 0,
                "invalid lot size")
        return v

    def price(self, v):
        v = dec(v, "price", True)
        require(v % self.price_step == 0, "unaligned price")
        return v


@dataclass(frozen=True)
class Tick:
    ms: int
    seq: int
    bid: Decimal
    ask: Decimal

    def __post_init__(self):
        integer(self.ms, "timestamp")
        integer(self.seq, "sequence")
        object.__setattr__(self, "bid", dec(self.bid, "bid", True))
        object.__setattr__(self, "ask", dec(self.ask, "ask", True))
        require(self.bid <= self.ask, "crossed quote")


def tick_digest(ticks):
    """Canonical normalized quote digest (distinct from raw archive SHA)."""
    h = sha256()
    for t in ticks:
        h.update((json.dumps([t.ms,t.seq,str(t.bid),str(t.ask)],
                             separators=(",",":")) + "\n").encode("ascii"))
    return h.hexdigest()


@dataclass(frozen=True)
class Tape:
    instrument: Instrument
    raw_sha256: str
    normalized_sha256: str
    start_ms: int
    end_ms: int
    max_gap_ms: int
    ticks: tuple[Tick, ...]

    def __post_init__(self):
        require(isinstance(self.instrument, Instrument), "instrument missing")
        digest(self.raw_sha256)
        digest(self.normalized_sha256)
        integer(self.start_ms, "start")
        integer(self.end_ms, "end")
        integer(self.max_gap_ms, "max gap", 1)
        require(self.start_ms < self.end_ms, "invalid coverage")
        require(isinstance(self.ticks, tuple) and bool(self.ticks), "empty or mutable tape")
        prev = None
        for t in self.ticks:
            require(isinstance(t, Tick), "invalid tick")
            require(self.start_ms <= t.ms <= self.end_ms, "tick outside coverage")
            self.instrument.price(t.bid)
            self.instrument.price(t.ask)
            if prev is not None:
                require(t.seq == prev.seq + 1 and t.ms >= prev.ms, "unordered or missing sequence")
                require(t.ms - prev.ms <= self.max_gap_ms, "internal coverage gap")
            prev = t
        require(self.ticks[0].ms-self.start_ms <= self.max_gap_ms and
                self.end_ms-self.ticks[-1].ms <= self.max_gap_ms, "edge coverage gap")
        require(tick_digest(self.ticks) == self.normalized_sha256, "quote digest mismatch")


@dataclass(frozen=True)
class Intent:
    order_id: str
    side: str
    kind: str
    lots: Decimal
    observed_ms: int
    expires_ms: int
    latency_ms: int
    trigger: Decimal | None = None
    cancelled_ms: int | None = None

    def __post_init__(self):
        ident(self.order_id, "order")
        require(self.side in ("buy","sell"), "invalid side")
        require(self.kind in ("market","limit","stop"), "invalid kind")
        object.__setattr__(self,"lots",dec(self.lots,"lots",True))
        integer(self.observed_ms,"observation")
        integer(self.expires_ms,"expiry")
        integer(self.latency_ms,"latency")
        require(self.expires_ms > self.observed_ms + self.latency_ms, "expiry before activation")
        require((self.trigger is None) == (self.kind == "market"), "invalid trigger")
        if self.trigger is not None:
            object.__setattr__(self,"trigger",dec(self.trigger,"trigger",True))
        if self.cancelled_ms is not None:
            integer(self.cancelled_ms,"cancellation")
            require(self.cancelled_ms >= self.observed_ms,"cancellation before observation")


@dataclass(frozen=True)
class Fill:
    order_id: str
    side: str
    ms: int
    seq: int
    lots: Decimal
    price: Decimal
    fee: Decimal
    quote: Decimal
    reason: str
    research_only: bool = True


@dataclass(frozen=True)
class Outcome:
    status: str
    fill: Fill | None = None


def make_fill(instrument, tick, order_id, side, lots, reason, limit=None):
    quote = tick.ask if side == "buy" else tick.bid
    price = (limit if limit is not None else
             quote + (instrument.slippage_per_unit if side == "buy"
                      else -instrument.slippage_per_unit))
    instrument.price(price)
    return Fill(order_id,side,tick.ms,tick.seq,lots,price,
                lots*instrument.fee_per_lot_side,quote,reason)


def execute(tape: Tape, order: Intent) -> Outcome:
    """Pure deterministic intent replay. Expiry/cancel take priority at ties.

    Never use any quote at observation timestamp, even with a higher sequence.
    No synthetic fill on missing quotes; no partial liquidity assumption.
    """
    i=tape.instrument
    i.lots(order.lots)
    if order.trigger is not None:
        i.price(order.trigger)
    require(tape.start_ms <= order.observed_ms < tape.end_ms, "observation outside tape")
    for t in tape.ticks:
        if t.ms <= order.observed_ms:
            continue
        if order.cancelled_ms is not None and t.ms >= order.cancelled_ms and order.cancelled_ms <= order.expires_ms:
            return Outcome("CANCELLED")
        if t.ms >= order.expires_ms:
            return Outcome("EXPIRED")
        if t.ms < order.observed_ms + order.latency_ms:
            continue
        q=t.ask if order.side=="buy" else t.bid
        if order.kind=="market":
            return Outcome("FILLED",make_fill(i,t,order.order_id,order.side,order.lots,"MARKET"))
        hit=(q<=order.trigger if order.side=="buy" else q>=order.trigger) if order.kind=="limit" else (
            q>=order.trigger if order.side=="buy" else q<=order.trigger)
        if hit:
            return Outcome("FILLED",make_fill(i,t,order.order_id,order.side,order.lots,
                                               order.kind.upper(),order.trigger if order.kind=="limit" else None))
    # A known terminal time inside covered tape is enough even without a quote at it.
    if order.cancelled_ms is not None and order.cancelled_ms<=min(tape.end_ms,order.expires_ms):
        return Outcome("CANCELLED")
    return Outcome("EXPIRED" if order.expires_ms<=tape.end_ms else "PENDING")


@dataclass(frozen=True)
class Target:
    price: Decimal
    lots: Decimal

    def __post_init__(self):
        object.__setattr__(self,"price",dec(self.price,"target",True))
        object.__setattr__(self,"lots",dec(self.lots,"target lots",True))


@dataclass(frozen=True)
class Protection:
    status: str
    exits: tuple[Fill, ...]
    remaining_lots: Decimal
    realized_net: Decimal


@dataclass(frozen=True)
class SessionProtectionTerms:
    """Explicit historical financing assumptions, not broker or risk approval."""
    session_flat_ms: int
    equity_before_entry: Decimal
    margin_fraction: Decimal
    stopout_fraction: Decimal

    def __post_init__(self):
        integer(self.session_flat_ms,"session flatten")
        for field in ("equity_before_entry","margin_fraction","stopout_fraction"):
            object.__setattr__(self,field,dec(getattr(self,field),field,
                                             field!="stopout_fraction"))
        require(self.margin_fraction<=1 and self.stopout_fraction<=1,
                "invalid session protection fractions")


def protect(tape: Tape, entry: Fill, stop, targets: tuple[Target,...],
            *, session_terms: SessionProtectionTerms | None = None) -> Protection:
    """Chronological stop and partial targets, no quote before the entry.
    Same entry timestamp: only adverse stop allowed; no favorable target.
    At later quotes stop first. Original stop remains unchanged after a partial.
    Fees for closed lots include entry/exit; no implied mark on remainder.
    Optional explicit session terms reserve both fees on open lots, check margin
    after stop and before target, then flatten any remainder on the first quote
    at/after the cutoff. The cutoff must be covered; missing exit fails closed.
    """
    i=tape.instrument
    require(entry.research_only is True and entry.side in ("buy","sell"),"invalid entry")
    i.lots(entry.lots);i.price(entry.price)
    require(entry.fee==entry.lots*i.fee_per_lot_side,"entry fee mismatch")
    require(entry.reason in ("MARKET","STOP","LIMIT"),"invalid entry reason")
    i.price(entry.quote)
    if entry.reason in ("MARKET","STOP"):
        expected=entry.quote+(i.slippage_per_unit if entry.side=="buy" else -i.slippage_per_unit)
        require(entry.price==expected,"entry quote/price mismatch")
    else:
        require(entry.price>=entry.quote if entry.side=="buy" else entry.price<=entry.quote,
                "limit entry quote/price mismatch")
    require(any(t.ms==entry.ms and t.seq==entry.seq and
                (t.ask if entry.side=="buy" else t.bid)==entry.quote for t in tape.ticks),"entry not bound to tape")
    stop=i.price(stop)
    require(isinstance(targets,tuple) and bool(targets),"missing targets")
    require(all(isinstance(t,Target) for t in targets),"invalid target")
    require(sum(t.lots for t in targets)==entry.lots,"target allocation mismatch")
    long=entry.side=="buy"
    require(stop<entry.price if long else stop>entry.price,"invalid stop")
    prices=[i.price(t.price) for t in targets]
    for t in targets:i.lots(t.lots)
    require(all(p>entry.price if long else p<entry.price for p in prices),"invalid targets")
    require(all(a<b if long else a>b for a,b in zip(prices,prices[1:])),"target order")
    if session_terms is not None:
        require(isinstance(session_terms,SessionProtectionTerms),"invalid session terms")
        require(entry.ms<session_terms.session_flat_ms<=tape.end_ms,
                "flatten outside covered session")
    exit_side="sell" if long else "buy"
    remaining=entry.lots;done=[];net=Decimal(0);idx=0
    def close(t,lots,reason,limit=None):
        nonlocal remaining,net
        f=make_fill(i,t,entry.order_id+":exit:"+str(len(done)+1),exit_side,lots,reason,limit)
        done.append(f);remaining-=lots
        net+=(f.price-entry.price)*(1 if long else -1)*lots*i.contract_units_per_lot-f.fee-lots*i.fee_per_lot_side
    for t in tape.ticks:
        if t.seq<entry.seq:continue
        q=t.bid if long else t.ask
        if (q<=stop if long else q>=stop):
            close(t,remaining,"ENTRY_STOP" if t.ms==entry.ms else "STOP");break
        if t.ms==entry.ms:continue
        if session_terms is not None:
            units=remaining*i.contract_units_per_lot
            used_margin=entry.price*units*session_terms.margin_fraction
            equity=(session_terms.equity_before_entry+net+
                    (q-entry.price)*(1 if long else -1)*units-
                    2*remaining*i.fee_per_lot_side)
            if equity<=used_margin*session_terms.stopout_fraction:
                close(t,remaining,"MARGIN_STOP");break
        while idx<len(targets) and (q>=targets[idx].price if long else q<=targets[idx].price):
            target=targets[idx];close(t,target.lots,"TARGET",target.price);idx+=1
        if remaining==0:break
        if session_terms is not None and t.ms>=session_terms.session_flat_ms:
            close(t,remaining,"SESSION_FLAT");break
    if session_terms is not None:
        require(remaining==0,"session flatten not observed")
    require(sum((f.lots for f in done),Decimal(0))+remaining==entry.lots,"quantity conservation")
    return Protection("CLOSED" if remaining==0 else "OPEN",tuple(done),remaining,net)
