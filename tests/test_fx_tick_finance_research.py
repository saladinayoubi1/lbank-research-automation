import unittest
from decimal import Decimal as D
from dataclasses import replace
from fx_tick_research import Instrument, FXContractError
from fx_tick_finance_research import ResearchTerms, assess_entry, stopout_reached

class FXFinanceTests(unittest.TestCase):
    def setUp(self):
        self.i=Instrument("TEST_XAUUSD","synthetic","0.001","100","0.01","0.01","10","3.5","0.01")
        self.t=ResearchTerms("0.01","0.2","0.01","100","0")
    def assess(self,**kwargs):
        args=dict(side="buy",lots="0.01",bid="4050.520",ask="4050.600",stop="4045.750",
                  equity="500",free_margin="500",aggregate_notional="0")
        args.update(kwargs)
        terms=args.pop("terms",self.t)
        return assess_entry(self.i,terms,**args)
    def test_gold_units_and_cost(self):
        r=self.assess()
        self.assertEqual(r.status,"WITHIN_RESEARCH_ASSUMPTIONS")
        self.assertEqual(r.notional,D("4050.610"))
        self.assertEqual(r.required_margin,D("40.50610"))
        self.assertEqual(r.planned_loss,D("4.94"))
        self.assertEqual(r.risk_budget,D("5"))
        self.assertFalse(r.execution_authorized)
    def test_spot_cap_blocks(self):
        self.assertEqual(self.assess(terms=replace(self.t,max_notional_multiple="1")).status,"NOTIONAL_CAP_EXCEEDED")
    def test_gap_reserve_explicit(self):
        self.assertEqual(self.assess(terms=replace(self.t,gap_reserve_per_unit="0.10")).status,"PLANNED_RISK_EXCEEDED")
    def test_insufficient_margin(self):
        self.assertEqual(self.assess(free_margin="40").status,"INSUFFICIENT_MARGIN")
    def test_immediate_stop(self):
        self.assertEqual(self.assess(stop="4050.55").status,"STOP_ALREADY_TOUCHED")
    def test_short_risk(self):
        r=self.assess(side="sell",stop="4055.40")
        self.assertEqual(r.planned_loss,D("4.97"))
    def test_aggregate_notional(self):
        r=self.assess(aggregate_notional="49000")
        self.assertEqual(r.status,"NOTIONAL_CAP_EXCEEDED")
    def test_no_missing_terms(self):
        with self.assertRaises(FXContractError):self.assess(terms=None)
    def test_stopout(self):
        self.assertTrue(stopout_reached(self.t,marked_equity="8",used_margin="40"))
        self.assertFalse(stopout_reached(self.t,marked_equity="8.01",used_margin="40"))
        self.assertTrue(stopout_reached(self.t,marked_equity="-1",used_margin="40"))
    def test_invalid_fractions(self):
        with self.assertRaises(FXContractError):replace(self.t,margin_fraction="0")
        with self.assertRaises(FXContractError):replace(self.t,risk_fraction="1.1")
    def test_research_never_authorizes(self):
        for a in ({},{"free_margin":"0"},{"stop":"4040"}):
            self.assertFalse(self.assess(**a).execution_authorized)
if __name__=="__main__":unittest.main()
