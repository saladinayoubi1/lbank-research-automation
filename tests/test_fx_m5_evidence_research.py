import unittest
from datetime import datetime, timezone, timedelta
from dataclasses import replace
from decimal import Decimal as D
from fx_tick_research import Instrument,Tick,Tape,SessionProtectionTerms,tick_digest,FXContractError
from fx_tick_finance_research import ResearchTerms
from fx_m5_evidence_research import M5Intent,build_receipt,verify_chain,GENESIS,hash_obj
from paper_event_store import validate_event,PaperEventError

class M5EvidenceTests(unittest.TestCase):
    def context(self):
        i=Instrument("TEST_XAUUSD","synthetic",".001","100",".01",".01","10","3.5",".01")
        t=tuple(Tick(ms,j,b,a) for j,(ms,b,a) in enumerate(((299999,"4000","4000.09"),(300001,"4000","4000.09"),(300002,"4000","4000.09"),(300003,"4005","4005.09"))))
        tape=Tape(i,"a"*64,tick_digest(t),299999,301000,1000,t)
        sig=M5Intent("s1","test","v1",300000,300001,300900,"buy",".01","3998.10","4004.10")
        epoch=datetime(1970,1,1,tzinfo=timezone.utc)
        source=(epoch+timedelta(milliseconds=300001)).isoformat()
        evaluated=(epoch+timedelta(milliseconds=300002)).isoformat()
        rs=dict(signal_id="s1",symbol=i.symbol,timeframe="minute5",strategy_id="test",strategy_version="v1",side="long",quantity="1",reference_price="4000.10",stop_price="3998.10",target_price="4004.10",source_timestamp=source,correlation_id="c",causation_id="c",provenance_kind="automatic")
        state=dict(equity="500",daily_start_equity="500",daily_realized_pnl="0",current_exposure="0",position_exposure="0",session_open=True,signals_today=0,seen_signal_ids=[],kill_switch=False,data_circuit_open=False,strategy_circuit_open=False,provider_circuit_open=False)
        policy=dict(policy_id="test",policy_version="v1",max_position_fraction="1",max_aggregate_fraction="1",max_daily_loss_fraction="1",max_drawdown_fraction="1",max_signals_per_session=0,max_signal_age_seconds=60,min_stop_distance_fraction=".000001",max_stop_distance_fraction="1",min_target_distance_fraction=".000001",supported_symbols=[i.symbol],supported_timeframes=["minute5"],eligible_strategies=[dict(id="test",version="v1")])
        return dict(tape=tape,signal=sig,terms=ResearchTerms(".01",".2",".01","100","0"),
                    session=SessionProtectionTerms(301000,"500",".01",".2"),risk_signal=rs,risk_state=state,risk_policy=policy,evaluated_at=evaluated,free_margin="500",aggregate_notional="0")
    def build(self,c):
        return build_receipt(sequence=1,previous_digest=GENESIS,**c)
    def test_actual_risk_denial_not_overridden(self):
        c=self.context();r=self.build(c)
        self.assertEqual(r["existing_risk"]["reason_code"],"position_size_limit")
        self.assertEqual(r["economics"]["status"],"WITHIN_RESEARCH_ASSUMPTIONS")
        self.assertEqual(D(r["protection"]["realized_net"]),D("3.93"))
        self.assertFalse(r["paper_execution_authority"])
        self.assertFalse(r["live_execution_authority"])
    def test_not_a_legacy_paper_event(self):
        with self.assertRaises(PaperEventError):validate_event(self.build(self.context()))
    def test_unit_forgery_rejected(self):
        c=self.context();c["risk_signal"]["quantity"]=".01"
        with self.assertRaises(FXContractError):self.build(c)
    def test_price_forgery_rejected(self):
        c=self.context();c["risk_signal"]["reference_price"]="4000"
        with self.assertRaises(FXContractError):self.build(c)
    def test_wrong_observation(self):
        c=self.context();c["signal"]=replace(c["signal"],observed_ms=300002)
        with self.assertRaises(FXContractError):self.build(c)
    def test_kill_switch_retained(self):
        c=self.context();c["risk_state"]["kill_switch"]=True
        r=self.build(c);self.assertEqual(r["existing_risk"]["reason_code"],"kill_switch_enabled")
        self.assertFalse(r["paper_execution_authority"])
    def test_stale_risk_binding(self):
        c=self.context();c["risk_signal"]["source_timestamp"]="1970-01-01T00:00:00+00:00"
        with self.assertRaises(FXContractError):self.build(c)
    def test_chain_replay(self):
        c=self.context();r=self.build(c)
        self.assertEqual(verify_chain((r,),(c,))["count"],1)
    def test_rehashed_tampering(self):
        c=self.context();r=self.build(c)
        r["protection"]["realized_net"]="100"
        r["receipt_digest"]=hash_obj({k:v for k,v in r.items() if k!="receipt_digest"})
        with self.assertRaises(FXContractError):verify_chain((r,),(c,))
    def test_wrong_equity(self):
        c=self.context();c["risk_state"]["equity"]="501"
        with self.assertRaises(FXContractError):self.build(c)
    def test_financing_mismatch(self):
        c=self.context();c["session"]=replace(c["session"],margin_fraction=".02")
        with self.assertRaises(FXContractError):self.build(c)
    def test_free_margin_binding(self):
        c=self.context();r=self.build(c)
        c["free_margin"]="499"
        with self.assertRaises(FXContractError):verify_chain((r,),(c,))
    def test_duplicate_signal(self):
        c=self.context();r=self.build(c)
        r2=build_receipt(sequence=2,previous_digest=r["receipt_digest"],**c)
        with self.assertRaises(FXContractError):verify_chain((r,r2),(c,c))
if __name__=="__main__":unittest.main()
