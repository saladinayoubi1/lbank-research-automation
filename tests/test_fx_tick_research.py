import unittest
from decimal import Decimal as D
from dataclasses import replace
from fx_tick_research import Instrument, Tick, Tape, Intent, Target, execute, protect, tick_digest, FXContractError, SessionProtectionTerms

class FXResearchTests(unittest.TestCase):
    def setUp(self):
        self.i=Instrument("TEST_XAUUSD","synthetic","0.01","100","0.01","0.01","10","3.50","0.01")
    def tape(self,values):
        ticks=tuple(Tick(ms,j,str(b),str(a)) for j,(ms,b,a) in enumerate(values))
        return Tape(self.i,"a"*64,tick_digest(ticks),0,100,100,ticks)
    def order(self,side="buy",kind="market",trigger=None,**kw):
        return Intent("test",side,kind,D(".02"),kw.get("observed",0),kw.get("expires",100),kw.get("latency",0),trigger,kw.get("cancel"))
    def test_side_quotes(self):
        t=self.tape([(0,100,101),(1,100,101)])
        self.assertEqual(execute(t,self.order()).fill.price,D("101.01"))
        self.assertEqual(execute(t,self.order("sell")).fill.price,D("99.99"))
    def test_same_timestamp_no_entry(self):
        t=self.tape([(0,100,101),(0,90,91),(1,110,111)])
        self.assertEqual(execute(t,self.order()).fill.seq,2)
    def test_latency(self):
        t=self.tape([(0,100,101),(1,100,101),(5,102,103)])
        self.assertEqual(execute(t,self.order(latency=5)).fill.ms,5)
    def test_limit_buy(self):
        t=self.tape([(0,100,101),(1,99,101),(2,98,99)])
        self.assertEqual(execute(t,self.order(kind="limit",trigger="100")).fill.price,D("100"))
        self.assertEqual(execute(t,self.order(kind="limit",trigger="100")).fill.ms,2)
    def test_limit_sell(self):
        t=self.tape([(0,100,101),(1,100,105),(2,103,104)])
        self.assertEqual(execute(t,self.order("sell","limit","102")).fill.price,D("102"))
    def test_stop_buy_gap(self):
        t=self.tape([(0,100,101),(1,110,111)])
        self.assertEqual(execute(t,self.order(kind="stop",trigger="105")).fill.price,D("111.01"))
    def test_stop_sell_gap(self):
        t=self.tape([(0,100,101),(1,90,91)])
        self.assertEqual(execute(t,self.order("sell","stop","95")).fill.price,D("89.99"))
    def test_expiry_priority(self):
        t=self.tape([(0,100,101),(10,90,91)])
        self.assertEqual(execute(t,self.order(kind="limit",trigger="95",expires=10)).status,"EXPIRED")
    def test_cancel_priority(self):
        t=self.tape([(0,100,101),(10,90,91)])
        self.assertEqual(execute(t,self.order(kind="limit",trigger="95",cancel=10)).status,"CANCELLED")
    def test_pending(self):
        t=self.tape([(0,100,101),(1,100,101)])
        self.assertEqual(execute(t,self.order(kind="limit",trigger="90",expires=110)).status,"PENDING")
    def test_invalid_quote(self):
        with self.assertRaises(FXContractError):Tick(0,0,"101","100")
        with self.assertRaises(FXContractError):Tick(0,0,float("nan"),"100")
    def test_gap_and_sequence(self):
        t=self.tape([(0,100,101),(20,100,101)])
        with self.assertRaises(FXContractError):replace(t,max_gap_ms=10)
        ticks=(t.ticks[0],replace(t.ticks[1],seq=2))
        with self.assertRaises(FXContractError):replace(t,ticks=ticks,normalized_sha256=tick_digest(ticks))
    def test_out_of_order(self):
        t=self.tape([(0,100,101),(20,100,101)])
        ticks=(t.ticks[1],t.ticks[0])
        with self.assertRaises(FXContractError):replace(t,ticks=ticks,normalized_sha256=tick_digest(ticks))
    def test_wrong_digest(self):
        t=self.tape([(0,100,101)])
        with self.assertRaises(FXContractError):replace(t,normalized_sha256="b"*64)
    def test_precision(self):
        with self.assertRaises(FXContractError):self.tape([(0,"100.001","101")])
        with self.assertRaises(FXContractError):self.i.lots("0.001")
    def test_cost_mandatory(self):
        with self.assertRaises(FXContractError):replace(self.i,fee_per_lot_side=None)
        with self.assertRaises(FXContractError):replace(self.i,slippage_per_unit="-0.01")
    def test_no_preentry_and_partial(self):
        t=self.tape([(0,90,91),(1,100,101),(2,105,106),(3,95,96)])
        e=execute(t,self.order()).fill
        p=protect(t,e,"98",(Target("104",".01"),Target("110",".01")))
        self.assertEqual([f.reason for f in p.exits],["TARGET","STOP"])
        self.assertEqual(p.remaining_lots,D(0))
        self.assertEqual(p.realized_net, (D("104")-D("101.01")) + (D("94.99")-D("101.01")) - D("0.14"))
    def test_same_timestamp_target_ignored(self):
        t=self.tape([(0,100,101),(1,100,101),(1,110,111),(2,100,101)])
        e=execute(t,self.order()).fill
        p=protect(t,e,"98",(Target("105",".02"),))
        self.assertEqual(p.status,"OPEN")
    def test_same_timestamp_stop(self):
        t=self.tape([(0,100,101),(1,100,101),(1,97,98),(2,110,111)])
        e=execute(t,self.order()).fill
        x=protect(t,e,"98",(Target("105",".02"),)).exits[0]
        self.assertEqual(x.price,D("96.99"))
        self.assertEqual(x.reason,"ENTRY_STOP")
    def test_entry_quote_price_mismatch(self):
        t=self.tape([(0,100,101),(1,100,101),(2,106,107)])
        e=execute(t,self.order()).fill
        with self.assertRaises(FXContractError):
            protect(t,replace(e,price=D("100")), "98",(Target("105",".02"),))
    def test_short_stop_ask(self):
        t=self.tape([(0,100,101),(1,100,101),(2,101,104)])
        e=execute(t,self.order("sell")).fill
        self.assertEqual(protect(t,e,"103",(Target("95",".02"),)).exits[0].price,D("104.01"))
    def test_bad_allocation(self):
        t=self.tape([(0,100,101),(1,100,101)])
        with self.assertRaises(FXContractError):protect(t,execute(t,self.order()).fill,"98",(Target("105",".01"),))
    def test_repeat_deterministic(self):
        t=self.tape([(0,100,101),(1,100,101),(2,106,107)])
        a=execute(t,self.order())
        self.assertEqual(a,execute(t,self.order()))
        self.assertEqual(protect(t,a.fill,"98",(Target("105",".02"),)),
                         protect(t,a.fill,"98",(Target("105",".02"),)))

    def terms(self,flat=10,equity="500",margin=".01",stopout=".2"):
        return SessionProtectionTerms(flat,equity,margin,stopout)
    def test_session_flat_first_quote(self):
        t=self.tape([(0,100,101),(1,100,101),(9,102,103),(11,103,104),(15,110,111)])
        e=execute(t,self.order()).fill
        p=protect(t,e,"98",(Target("108",".02"),),session_terms=self.terms())
        self.assertEqual(p.exits[0].reason,"SESSION_FLAT")
        self.assertEqual(p.exits[0].ms,11)
        self.assertEqual(p.exits[0].price,D("102.99"))
    def test_target_priority_at_flat(self):
        t=self.tape([(0,100,101),(1,100,101),(10,108,109)])
        e=execute(t,self.order()).fill
        p=protect(t,e,"98",(Target("108",".02"),),session_terms=self.terms())
        self.assertEqual(p.exits[0].reason,"TARGET")
    def test_stop_priority_at_flat(self):
        t=self.tape([(0,100,101),(1,100,101),(10,97,98)])
        e=execute(t,self.order()).fill
        self.assertEqual(protect(t,e,"98",(Target("108",".02"),),session_terms=self.terms()).exits[0].reason,"STOP")
    def test_margin_stop_before_flat(self):
        t=self.tape([(0,100,101),(1,100,101),(2,"98.50","99.50"),(10,110,111)])
        e=execute(t,self.order()).fill
        p=protect(t,e,"98",(Target("108",".02"),),session_terms=self.terms(equity="5"))
        self.assertEqual(p.exits[0].reason,"MARGIN_STOP")
        self.assertEqual(p.exits[0].price,D("98.49"))
    def test_stop_priority_over_margin(self):
        t=self.tape([(0,100,101),(1,100,101),(2,97,98)])
        e=execute(t,self.order()).fill
        self.assertEqual(protect(t,e,"98",(Target("108",".02"),),session_terms=self.terms(equity="5")).exits[0].reason,"STOP")
    def test_partial_then_flat(self):
        t=self.tape([(0,100,101),(1,100,101),(5,104,105),(10,103,104)])
        e=execute(t,self.order()).fill
        p=protect(t,e,"98",(Target("104",".01"),Target("108",".01")),session_terms=self.terms())
        self.assertEqual([x.reason for x in p.exits],["TARGET","SESSION_FLAT"])
        self.assertEqual(p.remaining_lots,D(0))
        self.assertEqual(p.realized_net,D("4.83"))
    def test_missing_flat_quote_fails_closed(self):
        t=self.tape([(0,100,101),(1,100,101),(9,102,103)])
        e=execute(t,self.order()).fill
        with self.assertRaises(FXContractError):protect(t,e,"98",(Target("108",".02"),),session_terms=self.terms())
    def test_flat_outside_coverage(self):
        t=self.tape([(0,100,101),(1,100,101)])
        e=execute(t,self.order()).fill
        with self.assertRaises(FXContractError):protect(t,e,"98",(Target("108",".02"),),session_terms=self.terms(flat=101))

if __name__=="__main__":
    unittest.main()
