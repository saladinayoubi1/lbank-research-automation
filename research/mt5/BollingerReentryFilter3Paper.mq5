// Frozen Bollinger Reentry research EA, XAUUSD M5.
// Native MT5 forward research shadow ledger. No broker orders, no Python or external runtime.
// Separate from historical tester. Never erase observed fills after a data fault.
#property strict
#property version "1.11"
#property description "XAUUSD M5 forward virtual research; demo feed only; no broker orders"

input int ServerUtcOffsetMinutes=9999;  // Explicit verified fixed UTC offset; UTC custom ticks = 0
input string RunTag="BR_FILTER3_PAPER_V1";
input string ExpectedDemoServer=""; // Exact server selected by owner; no account credentials // Unique per tester run; ASCII alphanumerics and underscores
input bool SelfTestOnly=false;

#define BAR_COUNT 144
#define BAR_MS 300000
#define DAY_MS 86400000
#define START_MS 21600000
#define END_MS 64800000
#define CUTOFF_MS 63000000
#define FLAT_MS 64500000
#define GAP_MS 60000

const double START_CASH=500.0,RISK=0.01,SLIP=0.01,FEE_PER_UNIT=0.07;
const double MARGIN_FRACTION=0.01,STOPOUT=0.30,RESERVE=0.25;
struct BidBar { double hi,lo,close; };
struct LedgerTrade {
   long signal_end,observed,entered,exited;
   int side,units;
   double entry,stop,target,exit_price,net,cash_after,planned_risk;
   string reason;
};
BidBar bars[BAR_COUNT];
LedgerTrade day_trades[];
long active_day=-1,last_ms=-1,first_ms=-1,observed_ms=-1,signal_ms=-1,entry_ms=-1;
int slot=-1,side=0,units=0,pending_side=0,day_signals=0,day_rejects=0,day_busy=0;
int admitted=0,rejected_days=0,total_signals=0,total_rejects=0,total_busy=0,trades=0,wins=0,losses=0;
long quote_count=0;
double cash=START_CASH,day_cash=START_CASH,peak=START_CASH,max_dd=0,gross_win=0,gross_loss=0;
double distance=0,entry=0,stop=0,target=0,planned=0,original_stop=0,best_mark=0;
bool bad_day=false,finished=false,self_ok=false;
int report=INVALID_HANDLE,summary=INVALID_HANDLE;
string fail_reason="";
bool forward_mode=false,halted=false,fixture_mode=false,started=false;
int journal=INVALID_HANDLE;
long bound_login=0,previous_raw_ms=-1;
double previous_bid=0,previous_ask=0;
ulong last_receive_ms=0;
int seq=0;
string state="INITIALIZING";

bool Record(const string kind,const long ms,const string detail) {
   if(fixture_mode) return true;
   if(journal==INVALID_HANDLE)return false;
   ResetLastError();
   uint n=FileWrite(journal,++seq,kind,ms,detail,side,units,DoubleToString(entry,3),
      DoubleToString(stop,3),DoubleToString(target,3),DoubleToString(cash,6));
   FileFlush(journal);
   return n>0&&GetLastError()==0;
}
void Halt(const string reason,const long ms) {
   if(halted)return;
   halted=true;pending_side=0;state=reason;
   Record(side!=0?"UNRESOLVED_OPEN_HALT":"HALT",ms,reason);
   Print("BR_PAPER_HALT ",reason," open_units=",units);
}
bool IdentityOK() {
   return AccountInfoInteger(ACCOUNT_LOGIN)==bound_login &&
      bound_login>0 && AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO &&
      AccountInfoString(ACCOUNT_SERVER)==ExpectedDemoServer && AccountInfoString(ACCOUNT_CURRENCY)=="USD";
}


long DayStart(const long ms) {return (ms/DAY_MS)*DAY_MS;}
double P(const double x) {return NormalizeDouble(x,3);}
bool QuoteOK(const double b,const double a) {
   return MathIsValidNumber(b)&&MathIsValidNumber(a)&&b>0&&a>=b&&MathAbs(MathRound(b*100)-b*100)<1e-6&&MathAbs(MathRound(a*100)-a*100)<1e-6;
}
double Z(const int i) {
   if(i<19 || i>=BAR_COUNT) return 0.0;
   double mean=0.0,var=0.0;
   for(int j=i-19;j<=i;j++) mean+=bars[j].close;
   mean/=20.0;
   for(int j=i-19;j<=i;j++) {double d=bars[j].close-mean;var+=d*d;}
   double sd=MathSqrt(var/20.0);
   return sd>0?(bars[i].close-mean)/sd:0.0;
}
double StopDistance(const int i) {
   if(i<14 || i>=BAR_COUNT) return 0.0;
   double sum=0.0;
   for(int j=i-13;j<=i;j++)
      sum+=MathMax(bars[j].hi-bars[j].lo,MathMax(MathAbs(bars[j].hi-bars[j-1].close),MathAbs(bars[j].lo-bars[j-1].close)));
   return MathCeil((1.5*sum/14.0)*100.0)/100.0;
}
int Signal(const int i) {
   if(i<20 || i>=BAR_COUNT) return 0;
   const double prev=Z(i-1),cur=Z(i);
   if(prev<-2.0 && cur>=-2.0) return 1;
   if(prev>2.0 && cur<=2.0) return -1;
   return 0;
}
bool TrendAllowed(const int i,const int s) {
   if(i<24||i>=BAR_COUNT)return false;
   double travel=0;
   for(int h=i-9;h<=i;h++)travel+=MathAbs(bars[h].close-bars[h-1].close);
   double drift=s*(bars[i].close-bars[i-10].close);
   return travel==0||drift>=0||-drift/travel<=.65;
}
int SizeUnits(const double equity,const double dist) {
   if(equity<=0 || dist<=0) return 0;
   return (int)MathMin(1000.0,MathFloor(equity*RISK/(dist+SLIP+FEE_PER_UNIT+RESERVE)+1e-9));
}
void Invalidate(const string reason) {
   if(bad_day)return;
   fail_reason=reason;
   bad_day=true;
   if(forward_mode) {
      pending_side=0;
      if(side!=0)Halt(reason,last_ms);
      else if(!Record("SESSION_INVALID",last_ms,reason))Halt("JOURNAL_WRITE_FAILED",last_ms);
   }
}
void ResetDay(const long day) {
   active_day=day; day_cash=cash; last_ms=-1; first_ms=-1; slot=-1; bad_day=false; fail_reason="";
   side=0;units=0;pending_side=0;day_signals=0;day_rejects=0;day_busy=0;
   observed_ms=-1;signal_ms=-1;entry_ms=-1;distance=0;entry=0;stop=0;target=0;planned=0;
   ArrayResize(day_trades,0);
}
void CloseVirtual(const long ms,const double price,const string reason) {
   double net=NormalizeDouble(units*(side*(price-entry)-FEE_PER_UNIT),6);
   day_cash=NormalizeDouble(day_cash+net,6);
   int n=ArraySize(day_trades);
   if(ArrayResize(day_trades,n+1)!=n+1){Invalidate("LEDGER_ALLOCATION");return;}
   day_trades[n].signal_end=signal_ms; day_trades[n].observed=observed_ms;
   day_trades[n].entered=entry_ms;day_trades[n].exited=ms;
   day_trades[n].side=side;day_trades[n].units=units;
   day_trades[n].entry=entry;day_trades[n].stop=original_stop;day_trades[n].target=target;
   day_trades[n].exit_price=price;day_trades[n].net=net;day_trades[n].cash_after=day_cash;
   day_trades[n].planned_risk=planned;day_trades[n].reason=reason;
   if(forward_mode) {
      cash=day_cash;trades++;if(net>0){wins++;gross_win+=net;}else if(net<0){losses++;gross_loss-=net;}
      peak=MathMax(peak,cash);max_dd=MathMax(max_dd,100*(peak-cash)/peak);
      if(!Record("CLOSE",ms,reason+"|exit="+DoubleToString(price,3)+"|net="+DoubleToString(net,6))) {
         Halt("CLOSE_JOURNAL_FAILED",ms);return;
      }
   }
   side=0;units=0;
}
void Protect(const long ms,const double bid,const double ask) {
   if(side==0 || bad_day) return;
   double mark=(side>0?bid:ask), adverse=P(mark-side*SLIP);
   if((side>0 && bid<=stop)||(side<0 && ask>=stop)) {
      CloseVirtual(ms,adverse,(ms==entry_ms?"ENTRY_STOP":(stop!=original_stop?"TRAIL_STOP":"STOP")));return;
   }
   if(ms==entry_ms) return; // Same timestamp may stop, but cannot target.
   double margin=units*entry*MARGIN_FRACTION;
   double marked=day_cash-units*FEE_PER_UNIT/2.0+units*side*(mark-entry);
   if(marked<=margin*STOPOUT) {CloseVirtual(ms,adverse,"MARGIN_STOP");return;}
   if((side>0 && bid>=target)||(side<0 && ask<=target)) {CloseVirtual(ms,target,"TARGET");return;}
   if(ms>=active_day+FLAT_MS){CloseVirtual(ms,adverse,"SESSION_FLAT");return;}
   if(side*(mark-best_mark)>0)best_mark=mark;
   double achieved=side*(best_mark-entry)/distance;
   if(achieved>=1.0){
      double proposed=P(entry+side*(MathFloor(achieved)-1.0)*distance);
      if(side*(proposed-stop)>0 && side*(mark-proposed)>0){
         stop=proposed;
         if(forward_mode&&!Record("TRAIL",ms,"breakeven protection"))Halt("TRAIL_JOURNAL_FAILED",ms);
      }
   }
}
void OpenPending(const long ms,const double bid,const double ask) {
   if(!pending_side || ms<=observed_ms) return;
   if(ms>=active_day+CUTOFF_MS || side!=0) {pending_side=0;day_rejects++;return;}
   int q=SizeUnits(day_cash,distance);
   double p=P(pending_side>0?ask+SLIP:bid-SLIP);
   if(q<1 || p<=0 || q*p*MARGIN_FRACTION>day_cash) {pending_side=0;day_rejects++;return;}
   side=pending_side;pending_side=0;units=q;entry=p;entry_ms=ms;
   stop=P(entry-side*distance);original_stop=stop;best_mark=entry;target=NormalizeDouble((side>0?MathCeil((entry+side*2.0*distance)*100.0-1e-7):MathFloor((entry+side*2.0*distance)*100.0+1e-7))/100.0,2);
   planned=units*(distance+SLIP+FEE_PER_UNIT+RESERVE);
   if(stop<=0||target<=0||planned>day_cash*RISK+1e-7) {Invalidate("ENTRY_ARITHMETIC");return;}
   if(forward_mode && !Record("OPEN",ms,"signal="+IntegerToString(signal_ms)+"|observed="+IntegerToString(observed_ms)+"|planned="+DoubleToString(planned,6))) {
      Halt("OPEN_JOURNAL_FAILED",ms);return;
   }
   Protect(ms,bid,ask);
}
void CommitDay() {
   if(active_day<0) return;
   if(forward_mode) {
      if(side!=0){Halt("SESSION_ENDED_WITH_UNRESOLVED_POSITION",last_ms);return;}
      bool incomplete=bad_day||slot!=BAR_COUNT-1||first_ms<0||last_ms<0||
         first_ms-active_day-START_MS>GAP_MS||active_day+END_MS-last_ms>GAP_MS;
      if(incomplete)rejected_days++;
      else admitted++;
      total_signals+=day_signals;total_rejects+=day_rejects;total_busy+=day_busy;
      if(!Record("SESSION_END",last_ms,incomplete?"INCOMPLETE":"END"))Halt("JOURNAL_WRITE_FAILED",last_ms);
      active_day=-1;pending_side=0;ArrayResize(day_trades,0);return;
   }
   if(slot!=BAR_COUNT-1 || first_ms<0 || last_ms<0 ||
      first_ms-active_day-START_MS>GAP_MS ||
      active_day+END_MS-last_ms>GAP_MS || side!=0)
      Invalidate("INCOMPLETE_SESSION_OR_UNCLOSED_POSITION");
   if(bad_day) {
      rejected_days++;
      PrintFormat("BR_DAY_REJECT %s %s",TimeToString((datetime)(active_day/1000),TIME_DATE),fail_reason);
   } else {
      for(int j=0;j<ArraySize(day_trades);j++) {
         LedgerTrade t=day_trades[j];
         trades++; if(t.net>0){wins++;gross_win+=t.net;}else if(t.net<0){losses++;gross_loss-=t.net;}
         peak=MathMax(peak,t.cash_after);max_dd=MathMax(max_dd,100*(peak-t.cash_after)/peak);
         if(report!=INVALID_HANDLE)
            FileWrite(report,t.signal_end,t.observed,t.entered,t.exited,t.side,t.units,DoubleToString(t.units/100.0,2),
                      DoubleToString(t.entry,3),DoubleToString(t.stop,3),DoubleToString(t.target,3),
                      DoubleToString(t.exit_price,3),DoubleToString(t.net,6),DoubleToString(t.cash_after,6),
                      DoubleToString(t.planned_risk,6),t.reason);
      }
      cash=day_cash;admitted++;total_signals+=day_signals;total_rejects+=day_rejects;total_busy+=day_busy;
      if(report!=INVALID_HANDLE) FileFlush(report);
      PrintFormat("BR_DAY_ACCEPT %s equity=%.6f trades=%d",TimeToString((datetime)(active_day/1000),TIME_DATE),cash,ArraySize(day_trades));
   }
   active_day=-1;side=0;pending_side=0;ArrayResize(day_trades,0);
}
void Feed(const long ms,const double bid,const double ask) {
   if(halted)return;
   if(ms<=0) {if(active_day>=0)Invalidate("INVALID_TIME");return;}
   long day=DayStart(ms),tod=ms-day;
   if(active_day>=0 && (day!=active_day || tod>=END_MS)) CommitDay();
   if(halted)return;
   if(tod<START_MS || tod>=END_MS) return;
   if(active_day<0) ResetDay(day);
   quote_count++;
   if(!QuoteOK(bid,ask)){Invalidate("BAD_QUOTE");return;}
   if(bad_day) return;
   if(last_ms>=0 && (ms<last_ms || ms-last_ms>GAP_MS)){Invalidate("TICK_GAP_OR_ORDER");return;}
   int k=(int)((tod-START_MS)/BAR_MS);
   if(slot<0) {
      first_ms=ms;
      if(k!=0||tod-START_MS>GAP_MS){Invalidate("MISSING_SESSION_START");return;}
   }
   bool busy_before=(side!=0 || pending_side!=0);
   Protect(ms,bid,ask);
   if(halted)return;
   if(pending_side!=0) OpenPending(ms,bid,ask);
   if(halted)return;
   if(k!=slot) {
      if(k!=slot+1){Invalidate("MISSING_M5_BAR");return;}
      if(slot>=20 && ms<active_day+CUTOFF_MS) {
         int s=Signal(slot);
         if(s!=0) {
            day_signals++;
            if(busy_before || side!=0 || pending_side!=0) day_busy++;
            else {
               double d=StopDistance(slot);
               if(d<=0||!TrendAllowed(slot,s)) day_rejects++;
               else {pending_side=s;distance=d;observed_ms=ms;signal_ms=day+START_MS+(long)(slot+1)*BAR_MS;}
            }
         }
      }
      slot=k;bars[k].hi=bid;bars[k].lo=bid;bars[k].close=bid;
   } else {
      bars[k].hi=MathMax(bars[k].hi,bid);bars[k].lo=MathMin(bars[k].lo,bid);bars[k].close=bid;
   }
   last_ms=ms;
}
bool Check(const bool ok,const string name) {
   Print("BR_SELFTEST ",(ok?"PASS ":"FAIL "),name);return ok;
}
bool RunSelfTests() {
   bool ok=true;
   for(int j=0;j<BAR_COUNT;j++){bars[j].hi=100;bars[j].lo=100;bars[j].close=100;}
   ok=Check(Z(19)==0,"zero_variance")&&ok;
   bars[19].hi=90;bars[19].lo=90;bars[19].close=90;
   ok=Check(Z(19)<-2 && Signal(20)==1,"long_reentry")&&ok;
   bars[19].hi=110;bars[19].lo=110;bars[19].close=110;
   ok=Check(Z(19)>2 && Signal(20)==-1,"short_reentry")&&ok;
   for(int j=0;j<BAR_COUNT;j++){bars[j].hi=101;bars[j].lo=99;bars[j].close=100;}
   ok=Check(MathAbs(StopDistance(20)-3.0)<1e-8,"sma_true_range")&&ok;
   ok=Check(SizeUnits(500,4.67)==1 && SizeUnits(500,4.68)==0,"risk_lot_floor")&&ok;
   for(int j=0;j<=24;j++)bars[j].close=100+j;
   ok=Check(!TrendAllowed(23,1)&&TrendAllowed(24,1)&&!TrendAllowed(24,-1),"filter3_warmup_and_direction")&&ok;
   for(int j=0;j<=24;j++)bars[j].close=100+(j%2);
   ok=Check(TrendAllowed(24,1)&&TrendAllowed(24,-1),"filter3_chop")&&ok;
   long day=(long)DAY_MS*20000;
   ResetDay(day);pending_side=1;distance=2;observed_ms=day+START_MS;signal_ms=observed_ms;
   OpenPending(observed_ms,4000,4000.1);
   ok=Check(side==0,"no_same_timestamp_entry")&&ok;
   OpenPending(observed_ms+1,4000,4000.1);
   ok=Check(side==1&&MathAbs(entry-4000.11)<1e-8&&units==2,"ask_entry_and_lots")&&ok;
   Protect(observed_ms+1,4005,4005.1);
   ok=Check(side==1,"no_same_timestamp_target")&&ok;
   Protect(observed_ms+2,4005,4005.1);
   ok=Check(side==0&&ArraySize(day_trades)==1&&MathAbs(day_trades[0].net-7.86)<1e-7,"target_net_cost")&&ok;
   ResetDay(day);pending_side=1;distance=2;observed_ms=day+START_MS;signal_ms=observed_ms;
   OpenPending(observed_ms+1,4000,4000.1);
   Protect(observed_ms+2,4002.12,4002.22);
   ok=Check(side==1&&stop==entry,"trail_breakeven")&&ok;
   Protect(observed_ms+3,4000.1,4000.2);
   ok=Check(side==0&&day_trades[0].reason=="TRAIL_STOP","trail_exit")&&ok;
   ResetDay(day);pending_side=-1;distance=2;observed_ms=day+START_MS;signal_ms=observed_ms;
   OpenPending(observed_ms+1,4000,4000.1);
   Protect(observed_ms+2,4001.99,4002.09);
   ok=Check(side==0&&ArraySize(day_trades)==1&&day_trades[0].reason=="STOP","short_ask_stop")&&ok;
   ResetDay(day);Feed(day+START_MS,4000,4000.1);Feed(day+START_MS+60001,4000,4000.1);
   ok=Check(bad_day,"gap_rejected")&&ok;
   CommitDay();
   ok=Check(rejected_days==1 && cash==START_CASH,"invalid_day_rollback")&&ok;
   for(long t=day+DAY_MS+START_MS;t<day+DAY_MS+END_MS;t+=30000)Feed(t,4000,4000.1);
   Feed(day+DAY_MS+END_MS,4000,4000.1);
   ok=Check(admitted==1 && trades==0 && cash==START_CASH,"full_constant_session")&&ok;
   ResetDay(day+2*DAY_MS);pending_side=1;distance=2;observed_ms=active_day+START_MS;signal_ms=observed_ms;
   OpenPending(observed_ms+1,4000,4003);
   ok=Check(side==0&&ArraySize(day_trades)==1&&day_trades[0].reason=="ENTRY_STOP","immediate_spread_stop")&&ok;
   ResetDay(day+3*DAY_MS);pending_side=1;distance=2;observed_ms=active_day+START_MS;signal_ms=observed_ms;
   OpenPending(observed_ms+1,4000,4000.1);Protect(active_day+FLAT_MS,4000,4000.1);
   ok=Check(side==0&&ArraySize(day_trades)==1&&day_trades[0].reason=="SESSION_FLAT","session_flat")&&ok;
   active_day=-1;side=0;pending_side=0;ArrayResize(day_trades,0);quote_count=0;
   // Forward-only fixtures: observed profit must survive later gap, and an
   // unresolved open position must halt instead of being erased or fabricated.
   forward_mode=true;fixture_mode=true;halted=false;cash=START_CASH;
   ResetDay(day+4*DAY_MS);pending_side=1;distance=2;observed_ms=active_day+START_MS;signal_ms=observed_ms;
   OpenPending(observed_ms+1,4000,4000.1);Protect(observed_ms+2,4005,4005.1);
   double saved=cash;
   Invalidate("FIXTURE_GAP_AFTER_CLOSE");CommitDay();
   ok=Check(saved>START_CASH && MathAbs(cash-saved)<1e-8 && !halted,"forward_no_profit_rollback")&&ok;
   ResetDay(day+5*DAY_MS);pending_side=1;distance=2;observed_ms=active_day+START_MS;signal_ms=observed_ms;
   OpenPending(observed_ms+1,4000,4000.1);Invalidate("FIXTURE_GAP_OPEN");
   ok=Check(halted&&side==1&&units>0&&MathAbs(cash-saved)<1e-8,"forward_unresolved_halt")&&ok;
   ResetDay(day+6*DAY_MS);
   Invalidate("FIRST_FAILURE");Invalidate("SECOND_FAILURE");
   ok=Check(fail_reason=="FIRST_FAILURE","retain_first_fault")&&ok;
   int rejected_before=rejected_days;
   ResetDay(day+7*DAY_MS);Feed(active_day+START_MS,4000,4000.1);CommitDay();
   ok=Check(rejected_days==rejected_before+1,"partial_session_rejected")&&ok;
   forward_mode=false;fixture_mode=false;halted=false;active_day=-1;side=0;pending_side=0;
   string fixture="BR_JOURNAL_FIXTURE_"+IntegerToString((long)GetTickCount64())+".csv";
   int f=OpenNewJournal(fixture);
   bool created=f!=INVALID_HANDLE;
   if(created){FileWrite(f,"PRESERVE");FileFlush(f);FileClose(f);}
   int duplicate=OpenNewJournal(fixture);
   if(duplicate!=INVALID_HANDLE)FileClose(duplicate);
   int readback=FileOpen(fixture,FILE_READ|FILE_CSV|FILE_ANSI|FILE_COMMON,',');
   bool preserved=false;
   if(readback!=INVALID_HANDLE){preserved=(FileReadString(readback)=="PRESERVE");FileClose(readback);}
   ok=Check(created&&duplicate==INVALID_HANDLE&&preserved,"journal_no_overwrite")&&ok;
   if(created)FileDelete(fixture,FILE_COMMON);
   return ok;
}
bool ValidTag() {
   int n=StringLen(RunTag);
   if(n<1||n>64)return false;
   for(int i=0;i<n;i++){
      ushort c=StringGetCharacter(RunTag,i);
      if(!((c>=48&&c<=57)||(c>=65&&c<=90)||(c>=97&&c<=122)||c==95))return false;
   }
   return true;
}
bool ContractOK() {
   return _Period==PERIOD_M5 && !SymbolInfoInteger(_Symbol,SYMBOL_CUSTOM) &&
      SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE)=="XAU" &&
      SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT)=="USD" &&
      MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE)-.01)<1e-8 &&
      MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE)-100)<1e-8 &&
      MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)-.01)<1e-8 &&
      MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP)-.01)<1e-8 &&
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX)>=10.0;
}
// Open read/write without truncation. Hold write exclusivity and inspect size
// after acquiring the handle, closing the existence-check race.
int OpenNewJournal(const string path) {
   if(FileIsExist(path,FILE_COMMON))return INVALID_HANDLE;
   int h=FileOpen(path,FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ,',');
   if(h==INVALID_HANDLE)return INVALID_HANDLE;
   if(FileSize(h)!=0){FileClose(h);return INVALID_HANDLE;}
   return h;
}
int OnInit() {
   if(MQLInfoInteger(MQL_TESTER)) {
      if(!SelfTestOnly||MQLInfoInteger(MQL_OPTIMIZATION))return INIT_FAILED;
      self_ok=RunSelfTests();return self_ok?INIT_SUCCEEDED:INIT_FAILED;
   }
   if(SelfTestOnly||!ValidTag()||ServerUtcOffsetMinutes<-840||ServerUtcOffsetMinutes>840||
      ServerUtcOffsetMinutes%5!=0||StringLen(ExpectedDemoServer)<1||!ContractOK()){
      Print("BR_PAPER_BLOCKED: exact native XAUUSD M5 contract, demo server, verified UTC offset and unique tag required");
      return INIT_PARAMETERS_INCORRECT;
   }
   bound_login=AccountInfoInteger(ACCOUNT_LOGIN);
   if(!IdentityOK()||!TerminalInfoInteger(TERMINAL_CONNECTED)){
      Print("BR_PAPER_BLOCKED: connected owner-selected USD demo account required");return INIT_FAILED;
   }
   string path="BR_FORWARD_"+RunTag+".csv";
   // Exclusive writer; existing run cannot be reset by a restart.
   if(FileIsExist(path,FILE_COMMON)){Print("BR_PAPER_BLOCKED: existing run; preserve ledger and reconcile before restarting");return INIT_FAILED;}
   journal=OpenNewJournal(path);
   if(journal==INVALID_HANDLE)return INIT_FAILED;
   if(FileWrite(journal,"seq","event","utc_ms","detail","side","units_oz","entry","stop","target","cash_usd")==0){
      FileClose(journal);journal=INVALID_HANDLE;return INIT_FAILED;
   }
   FileFlush(journal);
   forward_mode=true;started=true;state="WAIT_FOR_SESSION";
   if(!Record("START",(long)TimeGMT()*1000,"VIRTUAL_ONLY|symbol="+_Symbol+"|server="+ExpectedDemoServer+
      "|utc_offset="+IntegerToString(ServerUtcOffsetMinutes)+"|filter=3|reserve=0.25|trail_after_r=1|assumed_fee=0.07_per_oz|assumed_margin=0.01")){
      Halt("START_JOURNAL_FAILED",0);return INIT_FAILED;
   }
   if(!EventSetTimer(5)){Halt("TIMER_FAILED",0);return INIT_FAILED;}
   Print("BR_PAPER_STARTED virtual only. No broker orders. Waiting for fresh ticks and full session.");
   return INIT_SUCCEEDED;
}
void OnTick() {
   if(SelfTestOnly||!started||halted)return;
   if(!IdentityOK()||!ContractOK()){Halt("ACCOUNT_OR_CONTRACT_CHANGED",last_ms);return;}
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)){
      if(active_day>=0)Invalidate("DISCONNECTED");return;
   }
   MqlTick t;
   if(!SymbolInfoTick(_Symbol,t)||!QuoteOK(t.bid,t.ask)||t.time_msc<=0){
      if(active_day>=0)Invalidate("INVALID_TICK");return;
   }
   long ms=t.time_msc-(long)ServerUtcOffsetMinutes*60000;
   long now=(long)TimeGMT()*1000;
   // Fixed offset is explicit; reject stale/future data or changed server time mapping.
   if(now<=0||ms>now+3000||now-ms>60000){
      if(active_day>=0)Invalidate("STALE_OR_UTC_MAPPING");
      else state="WAIT_VERIFIED_UTC_TICK";
      return;
   }
   if(t.time_msc==previous_raw_ms&&t.bid==previous_bid&&t.ask==previous_ask)return;
   previous_raw_ms=t.time_msc;previous_bid=t.bid;previous_ask=t.ask;last_receive_ms=GetTickCount64();
   if(active_day<0)state="WAIT_FOR_SESSION";
   Feed(ms,t.bid,t.ask);
   if(!halted && active_day>=0)state=bad_day?"SKIPPED_INCOMPLETE_SESSION":"OBSERVING_VIRTUAL";
}
void OnTimer() {
   if(!started)return;
   if(!halted) {
      if(!IdentityOK()||!ContractOK())Halt("ACCOUNT_OR_CONTRACT_CHANGED",last_ms);
      else if(active_day>=0 && (!TerminalInfoInteger(TERMINAL_CONNECTED)||
            (last_receive_ms>0 && GetTickCount64()-last_receive_ms>60000))){
         if(!bad_day)Invalidate("QUOTE_TIMEOUT");
      }
      // Never invent a flatten price from a timer; unresolved exposure remains visible.
      if(!halted && active_day>=0 && (long)TimeGMT()*1000>=active_day+END_MS)CommitDay();
   }
   Comment("BollingerReentryPaper | VIRTUAL ONLY\n",state,"\n",
      "USD ",DoubleToString(cash,2)," | Closed ",trades," | Open oz ",units,
      "\nNo broker orders | UTC session 06:00–18:00\n",
      "Incomplete sessions skipped; unresolved exposure halts.");
}
double OnTester() {
   if(SelfTestOnly){Print("BR_PAPER_SELFTEST_RESULT ",self_ok?"PASS":"FAIL");return self_ok?1.0:0.0;}
   return 0.0;
}
void OnDeinit(const int reason) {
   EventKillTimer();
   if(started)Record(side!=0?"UNRESOLVED_DETACH":"DETACH",(long)TimeGMT()*1000,IntegerToString(reason));
   if(journal!=INVALID_HANDLE)FileClose(journal);
   if(started)Comment("");
}
