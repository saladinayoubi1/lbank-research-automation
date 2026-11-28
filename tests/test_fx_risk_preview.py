import unittest
from decimal import Decimal as D
from deterministic_risk import preview_fx_risk, evaluate_risk, RiskInputError
from fx_tick_research import Instrument
from fx_tick_finance_research import ResearchTerms
from dataclasses import replace

class FXRiskPreviewTests(unittest.TestCase):
    def setUp(self):
        self.i=Instrument("TEST_XAUUSD","synthetic",".001","100",".01",".01","10","3.5",".01")
        self.t=ResearchTerms(".01",".2",".01","12","0")
        self.s=dict(signal_id="s",symbol=self.i.symbol,timeframe="minute5",strategy_id="test",strategy_version="v1",side="long",quantity="1",reference_price="4050.610",stop_price="4045.750",target_price="4060.330",source_timestamp="2026-08-03T06:00:00Z",correlation_id="c",causation_id="c",provenance_kind="automatic")
        self.st=dict(equity="500",daily_start_equity="500",daily_realized_pnl="0",current_exposure="0",position_exposure="0",session_open=True,signals_today=0,seen_signal_ids=[],kill_switch=False,data_circuit_open=False,strategy_circuit_open=False,provider_circuit_open=False)
        self.p=dict(policy_id="fx-preview-test",policy_version="v2-preview",max_position_notional_multiple="10",max_aggregate_notional_multiple="12",max_daily_loss_fraction=".03",max_drawdown_fraction=".05",max_signals_per_session=0,max_signal_age_seconds=60,min_stop_distance_fraction=".00001",max_stop_distance_fraction="1",min_target_distance_fraction=".00001",supported_symbols=[self.i.symbol],supported_timeframes=["minute5"],eligible_strategies=[dict(id="test",version="v1")])
    def run_preview(self,**kw):
        a=dict(evaluated_at="2026-08-03T06:00:01Z",instrument=self.i,terms=self.t,bid="4050.520",ask="4050.600",free_margin="500")
        a.update(kw)
        return preview_fx_risk(self.s,self.st,self.p,**a)
    def test_explicit_fx_units_notional_and_margin(self):
        r=self.run_preview()
        self.assertEqual(r.status,"REVIEW_REQUIRED")
        self.assertEqual(r.proposed_notional,D("4050.610"))
        self.assertEqual(r.required_margin,D("40.50610"))
        self.assertEqual(r.planned_loss,D("4.94"))
        self.assertFalse(r.paper_execution_authority)
        self.assertFalse(hasattr(r,"allowed"))
    def test_v1_rejects_fx_policy_schema(self):
        with self.assertRaises(RiskInputError):evaluate_risk(self.s,self.st,self.p,evaluated_at="2026-08-03T06:00:01Z")
    def test_v1_unchanged_fraction_cap(self):
        p={k:v for k,v in self.p.items() if k not in ("max_position_notional_multiple","max_aggregate_notional_multiple")}
        p.update(max_position_fraction="10",max_aggregate_fraction="12")
        with self.assertRaises(RiskInputError):evaluate_risk(self.s,self.st,p,evaluated_at="2026-08-03T06:00:01Z")
    def test_position_limit(self):
        self.p["max_position_notional_multiple"]="8"
        self.assertEqual(self.run_preview().reason_code,"position_size_limit")
    def test_aggregate_limit(self):
        self.st["current_exposure"]="2000"
        self.assertEqual(self.run_preview().reason_code,"aggregate_exposure_limit")
    def test_planned_loss(self):
        self.s["stop_price"]="4044"
        self.assertEqual(self.run_preview().reason_code,"PLANNED_RISK_EXCEEDED")
    def test_margin(self):
        self.assertEqual(self.run_preview(free_margin="40").reason_code,"INSUFFICIENT_MARGIN")
    def test_common_boundaries(self):
        for key,reason,val in [("kill_switch","kill_switch_enabled",True),("data_circuit_open","data_circuit_open",True),("strategy_circuit_open","strategy_circuit_open",True),("provider_circuit_open","provider_circuit_open",True),("session_open","session_closed",False),("seen_signal_ids","signal_duplicate",["s"]),("daily_realized_pnl","daily_loss_limit","-16"),("equity","drawdown_limit","470")]:
            with self.subTest(key=key):
                old=self.st[key];self.st[key]=val
                try:self.assertEqual(self.run_preview().reason_code,reason)
                finally:self.st[key]=old
    def test_freshness(self):
        self.assertEqual(self.run_preview(evaluated_at="2026-08-03T06:02:00Z").reason_code,"signal_stale")
        self.assertEqual(self.run_preview(evaluated_at="2026-08-03T05:59:00Z").reason_code,"signal_timestamp_future")
    def test_wrong_quote(self):
        self.s["reference_price"]="4050.600"
        with self.assertRaises(RiskInputError):self.run_preview()
    def test_mismatched_terms(self):
        with self.assertRaises(RiskInputError):self.run_preview(terms=replace(self.t,max_notional_multiple="100"))
    def test_ineligible_strategy(self):
        self.s["strategy_version"]="v2"
        self.assertEqual(self.run_preview().reason_code,"strategy_ineligible")
    def test_risk_preview_is_never_execution(self):
        self.assertFalse(self.run_preview().paper_execution_authority)
        self.assertFalse(self.run_preview(free_margin="0").paper_execution_authority)
    def test_notional_stays_real(self):
        self.s["quantity"]="0.01"
        with self.assertRaises(ValueError):self.run_preview()
if __name__=="__main__":unittest.main()
