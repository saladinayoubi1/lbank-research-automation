"""Digest-checked historical FX CSV adapter for research only.

Explicit expected UTC dates distinguish missing sessions from closed days.
This adapter is for a pinned archive contract, not a streaming broker API.
Consumer must exhaust the iterator successfully before certifying a run.
"""
from __future__ import annotations
import csv
from datetime import date, datetime, timezone
from decimal import Decimal
import hashlib
import io
from pathlib import Path
import re
import zipfile

from fx_tick_research import Instrument, Tape, Tick, FXContractError, require, digest, integer, tick_digest

STAMP = re.compile(r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}Z")
HEADER = ["Exness","Symbol","Timestamp","Bid","Ask"]
DAY = 86_400_000
EPOCH = datetime(1970,1,1,tzinfo=timezone.utc)


def utc_ms(stamp):
    require(isinstance(stamp,str) and STAMP.fullmatch(stamp) is not None,
            "invalid UTC millisecond timestamp")
    try:
        t=datetime.strptime(stamp,"%Y-%m-%d %H:%M:%S.%fZ").replace(tzinfo=timezone.utc)
    except ValueError as exc:
        raise FXContractError("invalid UTC calendar timestamp") from exc
    delta=t-EPOCH
    return delta.days*DAY+delta.seconds*1000+delta.microseconds//1000


def session_tapes(path, *, expected_sha256, member_name, vendor, instrument,
                  expected_dates, session_start_ms, session_end_ms, max_gap_ms):
    """Yield one verified tape per explicitly expected UTC date, with absolute time.

    No symbol mapping/substitution. All source rows validated, including out of
    session rows. Expected dates MUST come from a reviewed calendar; this
    function cannot decide which dates are market holidays. Raw archive SHA and
    normalized tape SHA are separate. Do not certify partially consumed runs.
    """
    digest(expected_sha256)
    require(isinstance(instrument,Instrument),"missing instrument")
    require(instrument.source==vendor,"source identity mismatch")
    require(isinstance(vendor,str) and bool(vendor),"missing vendor")
    require(isinstance(member_name,str) and bool(member_name),"missing CSV member")
    require(isinstance(expected_dates,tuple) and bool(expected_dates),"missing expected dates")
    require(all(type(d) is date for d in expected_dates),"invalid expected date")
    require(tuple(sorted(set(expected_dates)))==expected_dates,"unordered or duplicate dates")
    integer(session_start_ms,"session start")
    integer(session_end_ms,"session end")
    integer(max_gap_ms,"max gap",1)
    require(0<=session_start_ms<session_end_ms<=DAY,"invalid UTC session")
    wanted=set(expected_dates)
    seen=set()
    current=None
    ticks=[]
    prev=None
    def build(day, records):
        base=(day-date(1970,1,1)).days*DAY
        require(bool(records),"missing expected session: "+day.isoformat())
        return Tape(instrument,expected_sha256,tick_digest(records),
                    base+session_start_ms,base+session_end_ms,max_gap_ms,tuple(records))
    # Single pinned descriptor for hashing and ZIP parsing; do not reopen by path.
    with Path(path).open("rb") as raw:
        require(hashlib.file_digest(raw,"sha256").hexdigest()==expected_sha256,"raw archive digest mismatch")
        raw.seek(0)
        with zipfile.ZipFile(raw) as arc:
            require(arc.namelist()==[member_name],"unexpected archive members")
            require(arc.testzip() is None,"archive CRC failure")
            with arc.open(member_name) as binary,io.TextIOWrapper(binary,encoding="utf-8-sig",newline="") as text:
                reader=csv.reader(text,strict=True)
                require(next(reader,None)==HEADER,"unexpected CSV header")
                for row in reader:
                    require(len(row)==5 and row[0]==vendor and row[1]==instrument.symbol,
                            "source row identity/schema mismatch")
                    stamp=utc_ms(row[2])
                    require(prev is None or stamp>=prev,"out-of-order source row")
                    prev=stamp
                    bid=instrument.price(row[3]);ask=instrument.price(row[4])
                    require(bid<=ask,"crossed source quote")
                    day=date.fromisoformat(row[2][:10])
                    if day!=current:
                        if current in wanted:
                            yield build(current,ticks)
                            seen.add(current)
                        current=day;ticks=[]
                    within=stamp%DAY
                    if day in wanted and session_start_ms<=within<session_end_ms:
                        ticks.append(Tick(stamp,len(ticks),bid,ask))
                if current in wanted:
                    yield build(current,ticks)
                    seen.add(current)
    require(seen==wanted,"missing expected UTC session dates: "+str(sorted(wanted-seen)))
