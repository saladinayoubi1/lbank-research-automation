import tempfile
import unittest
from datetime import date
from pathlib import Path
import hashlib
import zipfile

from fx_tick_research import Instrument, FXContractError
from fx_tick_archive_research import session_tapes, utc_ms

class FXArchiveTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path=Path(self.tmp.name)/"test.zip"
        self.i=Instrument("TEST_XAUUSD","exness","0.001","100","0.01","0.01","10","3.5","0.01")
        self.dates=(date(2026,8,3),)
        self.header='"Exness","Symbol","Timestamp","Bid","Ask"\n'
        self.rows=['exness,TEST_XAUUSD,2026-08-03 06:00:00.000Z,4000.001,4000.091\n',
                   'exness,TEST_XAUUSD,2026-08-03 06:00:00.001Z,4000.002,4000.092\n',
                   'exness,TEST_XAUUSD,2026-08-03 06:00:00.999Z,4000.003,4000.093\n']
    def write(self,rows=None,header=None):
        with zipfile.ZipFile(self.path,"w") as z:z.writestr("data.csv",(self.header if header is None else header)+"".join(self.rows if rows is None else rows))
        return hashlib.sha256(self.path.read_bytes()).hexdigest()
    def load(self,sha,**kw):
        params=dict(expected_sha256=sha,member_name="data.csv",vendor="exness",instrument=self.i,
                    expected_dates=self.dates,session_start_ms=21600000,session_end_ms=21601000,max_gap_ms=1000)
        params.update(kw)
        return list(session_tapes(self.path,**params))
    def test_valid_archive(self):
        tapes=self.load(self.write());self.assertEqual(len(tapes),1)
        self.assertEqual(len(tapes[0].ticks),3)
        self.assertEqual(tapes[0].ticks[0].ms,utc_ms("2026-08-03 06:00:00.000Z"))
    def test_wrong_hash(self):
        self.write()
        with self.assertRaises(FXContractError):self.load("a"*64)
    def test_wrong_symbol(self):
        with self.assertRaises(FXContractError):self.load(self.write([self.rows[0].replace("TEST_XAUUSD","OTHER")]))
    def test_wrong_vendor(self):
        with self.assertRaises(FXContractError):self.load(self.write([self.rows[0].replace("exness","other")]))
    def test_missing_date(self):
        with self.assertRaises(FXContractError):self.load(self.write(),expected_dates=(date(2026,8,4),))
    def test_bad_timestamp(self):
        with self.assertRaises(FXContractError):utc_ms("2026-08-03 06:00:00.000")
    def test_out_of_order(self):
        with self.assertRaises(FXContractError):self.load(self.write(self.rows[::-1]))
    def test_wrong_header(self):
        with self.assertRaises(FXContractError):self.load(self.write(header="vendor,symbol,time,bid,ask\n"))
    def test_gap(self):
        with self.assertRaises(FXContractError):self.load(self.write(),max_gap_ms=10)
    def test_same_timestamp_distinct_sequence(self):
        tapes=self.load(self.write([self.rows[0],self.rows[0],self.rows[-1]]))
        self.assertEqual([t.seq for t in tapes[0].ticks],[0,1,2])
    def test_invalid_outside_session(self):
        r='exness,OTHER,2026-08-03 05:00:00.000Z,1,2\n'
        with self.assertRaises(FXContractError):self.load(self.write([r]+self.rows))
    def test_missing_session_rows(self):
        r='exness,TEST_XAUUSD,2026-08-03 05:00:00.000Z,1,2\n'
        with self.assertRaises(FXContractError):self.load(self.write([r]))
if __name__=="__main__":unittest.main()
