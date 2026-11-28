import unittest
from types import SimpleNamespace as Obj
from fx_mt5_readonly_probe import probe,SourceExpectation
from fx_tick_research import FXContractError

class FakeAPI:
    ACCOUNT_TRADE_MODE_DEMO=0
    def __init__(self):
        self.terminal=Obj(connected=True,trade_allowed=False,tradeapi_disabled=True)
        self.account=Obj(login=123456,server="Example-Demo",trade_mode=0,trade_allowed=False,trade_expert=False,currency="USD")
        self.symbol=Obj(name="XAUUSD.test",currency_base="XAU",currency_profit="USD",visible=True,trade_tick_size=.001,trade_contract_size=100.,volume_min=.01,volume_max=100.,volume_step=.01)
        self.tick=Obj(time_msc=100000,bid=4050.001,ask=4050.091)
    def terminal_info(self):return self.terminal
    def account_info(self):return self.account
    def symbol_info(self,s):return self.symbol
    def symbol_info_tick(self,s):return self.tick

class ProbeTests(unittest.TestCase):
    def setUp(self):
        self.api=FakeAPI()
        self.e=SourceExpectation("Example-Demo","XAUUSD.test",5000,1000)
    def check(self):
        clock=iter((100100,100200))
        return probe(self.api,self.e,utc_now_ms=lambda:next(clock))
    def test_fresh_snapshot_no_authority_or_identity_leak(self):
        r=self.check()
        self.assertEqual(r["age_ms"],200)
        self.assertEqual(r["bid"],"4050.001")
        self.assertFalse(r["source_approved"])
        self.assertFalse(r["stream_completeness_verified"])
        self.assertFalse(r["paper_execution_authority"])
        self.assertNotIn("123456",str(r))
    def test_account_live_denied(self):
        self.api.account.trade_mode=2
        with self.assertRaises(FXContractError):self.check()
    def test_trading_permissions_denied(self):
        for obj,key,value in [(self.api.terminal,"trade_allowed",True),(self.api.terminal,"tradeapi_disabled",False),(self.api.account,"trade_allowed",True),(self.api.account,"trade_expert",True)]:
            old=getattr(obj,key);setattr(obj,key,value)
            with self.assertRaises(FXContractError):self.check()
            setattr(obj,key,old)
    def test_wrong_server(self):
        self.api.account.server="Other-Demo"
        with self.assertRaises(FXContractError):self.check()
    def test_wrong_currency(self):
        self.api.account.currency="USDT"
        with self.assertRaises(FXContractError):self.check()
    def test_wrong_symbol(self):
        self.api.symbol.name="XAUUSDT"
        with self.assertRaises(FXContractError):self.check()
    def test_wrong_base(self):
        self.api.symbol.currency_base="BTC"
        with self.assertRaises(FXContractError):self.check()
    def test_stale_quote(self):
        self.api.tick.time_msc=90000
        with self.assertRaises(FXContractError):self.check()
    def test_future_quote(self):
        self.api.tick.time_msc=100201
        with self.assertRaises(FXContractError):self.check()
    def test_crossed_quote(self):
        self.api.tick.bid=4051.
        with self.assertRaises(FXContractError):self.check()
    def test_wrong_grid(self):
        self.api.tick.bid=4050.0015
        with self.assertRaises(FXContractError):self.check()
    def test_account_switch(self):
        original=self.api.account_info
        calls=[0]
        def changed():
            calls[0]+=1
            if calls[0]==2:self.api.account.login=654321
            return original()
        self.api.account_info=changed
        with self.assertRaises(FXContractError):self.check()
if __name__=="__main__":unittest.main()
