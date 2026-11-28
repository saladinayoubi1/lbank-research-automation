"""Explicit FX account economics for research, not a RiskDecision or authorization.

No policy default; a caller must supply reviewed terms. The frozen historical
assumptions can be studied but do not certify prospective broker economics.
"""
from __future__ import annotations
from dataclasses import dataclass
from decimal import Decimal
from fx_tick_research import Instrument, dec, require


@dataclass(frozen=True)
class ResearchTerms:
    margin_fraction: Decimal
    stopout_fraction: Decimal
    risk_fraction: Decimal
    max_notional_multiple: Decimal
    gap_reserve_per_unit: Decimal

    def __post_init__(self):
        for field in ("margin_fraction","stopout_fraction","risk_fraction",
                      "max_notional_multiple","gap_reserve_per_unit"):
            object.__setattr__(self,field,dec(getattr(self,field),field,
                field in ("margin_fraction","risk_fraction","max_notional_multiple")))
        require(self.margin_fraction<=1 and self.stopout_fraction<=1 and self.risk_fraction<=1,
                "invalid account fractions")


@dataclass(frozen=True)
class ResearchAssessment:
    status: str
    notional: Decimal
    required_margin: Decimal
    planned_loss: Decimal
    risk_budget: Decimal
    immediate_spread_cost: Decimal
    roundtrip_fee: Decimal
    execution_authorized: bool = False


def assess_entry(instrument: Instrument, terms: ResearchTerms, *, side, lots,
                 bid, ask, stop, equity, free_margin, aggregate_notional):
    """Conservative arithmetic assessment with explicit economic assumptions.

    Equity and free margin are pre-entry USD. Aggregate exposure is absolute USD
    notional, not posted collateral. A risk reserve does not guarantee stop fills.
    """
    require(isinstance(instrument,Instrument) and isinstance(terms,ResearchTerms),"missing terms")
    require(side in ("buy","sell"),"invalid side")
    lots=instrument.lots(lots)
    bid=instrument.price(bid);ask=instrument.price(ask);stop=instrument.price(stop)
    require(bid<=ask,"crossed quote")
    equity=dec(equity,"equity",True)
    free_margin=dec(free_margin,"free_margin")
    aggregate=dec(aggregate_notional,"aggregate_notional")
    require(free_margin<=equity,"free margin exceeds equity")
    units=lots*instrument.contract_units_per_lot
    entry=ask+instrument.slippage_per_unit if side=="buy" else bid-instrument.slippage_per_unit
    instrument.price(entry)
    require(stop<entry if side=="buy" else stop>entry,"invalid stop")
    notional=entry*units
    margin=notional*terms.margin_fraction
    fee=2*lots*instrument.fee_per_lot_side
    spread=(ask-bid+instrument.slippage_per_unit)*units
    risk=(abs(entry-stop)+instrument.slippage_per_unit+terms.gap_reserve_per_unit)*units+fee
    budget=equity*terms.risk_fraction
    if (bid<=stop if side=="buy" else ask>=stop):
        status="STOP_ALREADY_TOUCHED"
    elif risk>budget:
        status="PLANNED_RISK_EXCEEDED"
    elif aggregate+notional>equity*terms.max_notional_multiple:
        status="NOTIONAL_CAP_EXCEEDED"
    elif margin+spread+fee>=free_margin:
        status="INSUFFICIENT_MARGIN"
    else:
        status="WITHIN_RESEARCH_ASSUMPTIONS"
    return ResearchAssessment(status,notional,margin,risk,budget,spread,fee)


def stopout_reached(terms: ResearchTerms, *, marked_equity, used_margin):
    require(isinstance(terms,ResearchTerms),"missing terms")
    # Marked equity may be negative after a gap.
    require(isinstance(marked_equity,(str,Decimal,int)) and not isinstance(marked_equity,bool),
            "marked equity must be exact")
    try:
        equity=Decimal(marked_equity)
    except ArithmeticError as exc:
        raise ValueError("invalid marked equity") from exc
    require(equity.is_finite(),"invalid marked equity")
    margin=dec(used_margin,"used margin",True)
    return equity<=margin*terms.stopout_fraction
