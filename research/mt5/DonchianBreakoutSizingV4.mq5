// Independent Donchian closed-bar breakout research EA, XAUUSD M5. Not instructor-certified.
// Virtual historical ledger only. No order functions, no live or demo account execution.
// Full-session data-quality admission is retrospective, not forward qualification.
#property strict
#property version "1.03"
input int Scenario=0; // 0..11: frozen V4 research matrix, no promotion
#property description "XAUUSD M5 frozen research replay; Strategy Tester only; virtual ledger"

input int ServerUtcOffsetMinutes=120; // Fixed-clock sensitivity hypothesis; not historically verified
input int AlternateUtcOffsetMinutes=180; // Alternate fixed-clock hypothesis
input string RunTag="DONCHIAN_ROBUST_V4"; // Unique per tester run; ASCII alphanumerics and underscores
input bool SelfTestOnly=false;

#define BAR_COUNT 144
#define BAR_MS 300000
#define DAY_MS 86400000
#define START_MS 21600000
#define END_MS 64800000
#define CUTOFF_MS 63000000
#define FLAT_MS 64500000
#define GAP_MS 60000

const double START_CASH=500.0;
double SLIP=0.01,FEE_PER_UNIT=0.07;
const double MARGIN_FRACTION=0.01;
double RISK=.01,STOPOUT=.30,RR=2.0,trail=0.0,spread_cap=0.0;
int filter=0,window=0;
string tag="";
double original_stop=0, best_mark=0;
int risk_overruns=0;
int day_size_rejects=0,total_size_rejects=0,day_margin_rejects=0,total_margin_rejects=0;
double reserve=0.0;
int clock_mode=0;
int OffsetFor(const long server_ms){
   if(clock_mode==1)return ServerUtcOffsetMinutes;
   if(clock_mode==2)return AlternateUtcOffsetMinutes;
   // Research hypothesis only: UTC+3 before Oct 25, UTC+2 afterwards.
   return server_ms<(long)D'2026.10.25 04:00:00'*1000?180:120;
}
double stop_factor=1.5;
double reentry_z=2.0;
int lookback=40;
int direction_only=0;
bool confirm_second=false;
double break_buffer=0.0,efficiency_min=0.0;
void Configure(){
   // Frozen V3 S5 control; every sizing scenario uses the native 1 oz minimum.
   reserve=.25;trail=0;lookback=40;direction_only=1;confirm_second=true;RR=2.5;
   if(Scenario==1)clock_mode=1;
   if(Scenario==2)clock_mode=2;
   if(Scenario==3){SLIP=.02;FEE_PER_UNIT=.14;}
   if(Scenario==4){clock_mode=1;SLIP=.02;FEE_PER_UNIT=.14;}
   if(Scenario==5)stop_factor=1.25;
   if(Scenario==6)stop_factor=1.0;
   if(Scenario==7){stop_factor=1.25;clock_mode=1;SLIP=.02;FEE_PER_UNIT=.14;}
   if(Scenario==8){stop_factor=1.0;clock_mode=1;SLIP=.02;FEE_PER_UNIT=.14;}
   if(Scenario==9){lookback=30;stop_factor=1.25;}
   if(Scenario==10){stop_factor=1.25;reserve=.50;}
   if(Scenario==11){RR=2.25;stop_factor=1.25;}
}

struct BidBar { double hi,lo,close; };
struct LedgerTrade {
   long signal_end,observed,entered,exited;
   int side,units;
   double entry,stop,target,exit_price,net,cash_after,planned_risk,exit_stop;
   string reason;
};
BidBar bars[BAR_COUNT];
LedgerTrade day_trades[];
long active_day=-1,last_ms=-1,first_ms=-1,observed_ms=-1,signal_ms=-1,entry_ms=-1;
int slot=-1,side=0,units=0,pending_side=0,day_signals=0,day_rejects=0,day_busy=0;
int admitted=0,rejected_days=0,total_signals=0,total_rejects=0,total_busy=0,trades=0,wins=0,losses=0;
long quote_count=0;
double cash=START_CASH,day_cash=START_CASH,peak=START_CASH,max_dd=0,gross_win=0,gross_loss=0;
double distance=0,entry=0,stop=0,target=0,planned=0;
double mark_peak=START_CASH,mark_dd=0,day_mark_peak=START_CASH,day_mark_dd=0;
bool bad_day=false,finished=false,self_ok=false;
int report=INVALID_HANDLE,summary=INVALID_HANDLE;
string fail_reason="";

long DayStart(const long ms) {return (ms/DAY_MS)*DAY_MS;}
double P(const double x) {return NormalizeDouble(x,3);}
// XAUUSD contract tick is .01. Round target away from entry to avoid optimistic touches.
double TargetGrid(const double x,const int direction){return NormalizeDouble((direction>0?MathCeil(x*100.0-1e-7):MathFloor(x*100.0+1e-7))/100.0,2);}
bool GridOK(const double p){return MathAbs(p*100.0-MathRound(p*100.0))<1e-6;}
bool QuoteOK(const double b,const double a) {
   return MathIsValidNumber(b)&&MathIsValidNumber(a)&&b>0&&a>=b&&GridOK(b)&&GridOK(a);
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
   return MathCeil((stop_factor*sum/14.0)*100.0)/100.0;
}
int Signal(const int i) {
   int last=confirm_second?i-1:i;
   if(last<lookback||i>=BAR_COUNT)return 0;
   double hi=bars[last-lookback].hi,lo=bars[last-lookback].lo;
   for(int j=last-lookback+1;j<last;j++){hi=MathMax(hi,bars[j].hi);lo=MathMin(lo,bars[j].lo);}
   double buffer=break_buffer*StopDistance(last)/stop_factor;
   int sig=0;
   if(bars[last].close>hi+buffer&&bars[i].close>hi+buffer)sig=1;
   if(bars[last].close<lo-buffer&&bars[i].close<lo-buffer)sig=-1;
   if(sig==0||(direction_only!=0&&sig!=direction_only))return 0;
   if(efficiency_min>0){
      double travel=0;
      for(int j=i-9;j<=i;j++)travel+=MathAbs(bars[j].close-bars[j-1].close);
      double drift=sig*(bars[i].close-bars[i-10].close);
      if(travel<=0||drift/travel<efficiency_min)return 0;
   }
   return sig;
}
int SizeUnits(const double equity,const double dist) {
   if(equity<=0 || dist<=0) return 0;
   return (int)MathMin(1000.0,MathFloor(equity*RISK/(dist+SLIP+FEE_PER_UNIT+reserve)+1e-9));
}
void Invalidate(const string reason) {
   if(!bad_day) fail_reason=reason;
   bad_day=true;
}
void ResetDay(const long day) {
   active_day=day; day_cash=cash;day_mark_peak=mark_peak;day_mark_dd=mark_dd; last_ms=-1; first_ms=-1; slot=-1; bad_day=false; fail_reason="";
   side=0;units=0;pending_side=0;day_signals=0;day_rejects=0;day_busy=0;day_size_rejects=0;day_margin_rejects=0;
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
   day_trades[n].exit_price=price;day_trades[n].exit_stop=stop;day_trades[n].net=net;day_trades[n].cash_after=day_cash;
   day_trades[n].planned_risk=planned;day_trades[n].reason=reason;
   side=0;units=0;
}
void MarkEquity(const double bid,const double ask){
   // Conservative hypothetical liquidation including exit slippage and full fee.
   double equity=day_cash;
   if(side!=0){double mark=(side>0?bid:ask);equity+=units*(side*(mark-entry)-SLIP-FEE_PER_UNIT);}
   day_mark_peak=MathMax(day_mark_peak,equity);
   if(day_mark_peak>0)day_mark_dd=MathMax(day_mark_dd,100*(day_mark_peak-equity)/day_mark_peak);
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
   // Raise protection only after checking the existing stop/target; next tick applies it.
   if(trail>0){
      if(side*(mark-best_mark)>0)best_mark=mark;
      double achieved=side*(best_mark-entry)/distance;
      if(achieved>=1.0){
         double step=MathFloor(achieved);
         double proposed=P(entry+side*(step-trail)*distance);
         if(side*(proposed-stop)>0 && side*(mark-proposed)>0)stop=proposed;
      }
   }
}
void OpenPending(const long ms,const double bid,const double ask) {
   if(!pending_side || ms<=observed_ms) return;
   if(ms>=active_day+CUTOFF_MS || side!=0) {pending_side=0;day_rejects++;return;}
   int q=SizeUnits(day_cash,distance);
   double p=P(pending_side>0?ask+SLIP:bid-SLIP);
   if(q<1){pending_side=0;day_rejects++;day_size_rejects++;return;}
   if(p<=0 || q*p*MARGIN_FRACTION>day_cash || (spread_cap>0 && ask-bid>spread_cap)) {if(p>0&&q*p*MARGIN_FRACTION>day_cash)day_margin_rejects++;pending_side=0;day_rejects++;return;}
   side=pending_side;pending_side=0;units=q;entry=p;entry_ms=ms;
   stop=P(entry-side*distance);original_stop=stop;best_mark=entry;target=TargetGrid(entry+side*RR*distance,side);
   planned=units*(distance+SLIP+FEE_PER_UNIT+reserve);
   if(stop<=0||target<=0||planned>day_cash*RISK+1e-7) {Invalidate("ENTRY_ARITHMETIC");return;}
   Protect(ms,bid,ask);
}
void CommitDay() {
   if(active_day<0) return;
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
         if(t.net<0 && -t.net>(t.cash_after-t.net)*RISK+1e-7)risk_overruns++;
         trades++; if(t.net>0){wins++;gross_win+=t.net;}else if(t.net<0){losses++;gross_loss-=t.net;}
         peak=MathMax(peak,t.cash_after);max_dd=MathMax(max_dd,100*(peak-t.cash_after)/peak);
         if(report!=INVALID_HANDLE)
            FileWrite(report,t.signal_end,t.observed,t.entered,t.exited,t.side,t.units,DoubleToString(t.units/100.0,2),
                      DoubleToString(t.entry,3),DoubleToString(t.stop,3),DoubleToString(t.target,3),
                      DoubleToString(t.exit_price,3),DoubleToString(t.net,6),DoubleToString(t.cash_after,6),
                      DoubleToString(t.planned_risk,6),t.reason,DoubleToString(t.exit_stop,3));
      }
      cash=day_cash;mark_peak=day_mark_peak;mark_dd=day_mark_dd;admitted++;total_signals+=day_signals;total_rejects+=day_rejects;total_busy+=day_busy;total_size_rejects+=day_size_rejects;total_margin_rejects+=day_margin_rejects;
      if(report!=INVALID_HANDLE) FileFlush(report);
      PrintFormat("BR_DAY_ACCEPT %s equity=%.6f trades=%d",TimeToString((datetime)(active_day/1000),TIME_DATE),cash,ArraySize(day_trades));
   }
   active_day=-1;side=0;pending_side=0;ArrayResize(day_trades,0);
}
void Feed(const long ms,const double bid,const double ask) {
   if(ms<=0) {if(active_day>=0)Invalidate("INVALID_TIME");return;}
   long day=DayStart(ms),tod=ms-day;
   if(active_day>=0 && (day!=active_day || tod>=END_MS)) CommitDay();
   if(tod<START_MS || tod>=END_MS) return;
   if(active_day<0) ResetDay(day);
   quote_count++;
   if(!QuoteOK(bid,ask)){Invalidate("BAD_QUOTE");return;}
   if(bad_day) return;
   if(last_ms>=0 && (ms<last_ms || ms-last_ms>GAP_MS)){PrintFormat("BR_GAP day=%s previous=%I64d current=%I64d delta_ms=%I64d",TimeToString((datetime)(active_day/1000),TIME_DATE),last_ms,ms,ms-last_ms);Invalidate("TICK_GAP_OR_ORDER");return;}
   int k=(int)((tod-START_MS)/BAR_MS);
   if(slot<0) {
      first_ms=ms;
      if(k!=0||tod-START_MS>GAP_MS){Invalidate("MISSING_SESSION_START");return;}
   }
   bool busy_before=(side!=0 || pending_side!=0);
   Protect(ms,bid,ask);
   if(pending_side!=0) OpenPending(ms,bid,ask);
   if(k!=slot) {
      if(k!=slot+1){Invalidate("MISSING_M5_BAR");return;}
      if(slot>=lookback && ms<active_day+CUTOFF_MS) {
         int s=Signal(slot);
         if(s!=0) {
            day_signals++;
            if(busy_before || side!=0 || pending_side!=0) day_busy++;
            else {
               double d=StopDistance(slot);
               bool allowed=true;
               if(filter>0){
                  double mean=0;for(int j=slot-19;j<=slot;j++)mean+=bars[j].close;
                  mean/=20.0;
                  // Closed-bar direction filter: 20-bar mean slope over five bars.
                  if(slot<24)allowed=false;
                  else {double past=0;for(int j=slot-24;j<=slot-5;j++)past+=bars[j].close;past/=20.0;
                     double slope=s*(mean-past);
                     double threshold=d/1.5;
                     // 1 strict direction; 2 avoid steep opposing trend;
                     // 3 avoid high directional efficiency; 4 short-term reversal confirmation.
                     if(filter==1)allowed=slope>0;
                     if(filter==2)allowed=slope>=-0.5*threshold;
                     if(filter==3){
                        double travel=0;
                        for(int h=slot-9;h<=slot;h++)travel+=MathAbs(bars[h].close-bars[h-1].close);
                        double drift=s*(bars[slot].close-bars[slot-10].close);
                        allowed=(travel==0||drift>=0||-drift/travel<=.65);
                     }
                     if(filter==4)allowed=s*(bars[slot].close-bars[slot-1].close)>0;}
               }
               if(window==1 && (ms-day<28800000 || ms-day>=57600000))allowed=false;
               if(d<=0 || !allowed) day_rejects++;
               else {pending_side=s;distance=d;observed_ms=ms;signal_ms=day+START_MS+(long)(slot+1)*BAR_MS;}
            }
         }
      }
      slot=k;bars[k].hi=bid;bars[k].lo=bid;bars[k].close=bid;
   } else {
      bars[k].hi=MathMax(bars[k].hi,bid);bars[k].lo=MathMin(bars[k].lo,bid);bars[k].close=bid;
   }
   MarkEquity(bid,ask);
   last_ms=ms;
}
bool Check(const bool ok,const string name) {
   Print("BR_SELFTEST ",(ok?"PASS ":"FAIL "),name);return ok;
}
bool RunSelfTests() {
   bool ok=true;
   direction_only=0;confirm_second=false;lookback=20;
   for(int j=0;j<BAR_COUNT;j++){bars[j].hi=100;bars[j].lo=100;bars[j].close=100;}
   ok=Check(Signal(19)==0&&Signal(20)==0,"warmup_and_equal_range")&&ok;
   bars[20].close=101;
   ok=Check(Signal(20)==1,"closed_bar_up_breakout")&&ok;
   bars[20].close=99;
   ok=Check(Signal(20)==-1,"closed_bar_down_breakout")&&ok;
   lookback=40;
   ok=Check(Signal(39)==0&&Signal(40)==0,"long_channel_warmup")&&ok;
   lookback=20;
   bars[20].close=101;bars[21].close=101;confirm_second=true;
   ok=Check(Signal(20)==0&&Signal(21)==1,"second_close_confirmation")&&ok;
   bars[21].close=100;
   ok=Check(Signal(21)==0,"reject_failed_second_close")&&ok;
   confirm_second=false;
   direction_only=1;bars[20].close=99;
   ok=Check(Signal(20)==0,"long_only_reject_short")&&ok;
   direction_only=0;
   for(int j=0;j<BAR_COUNT;j++){bars[j].hi=101;bars[j].lo=99;bars[j].close=100;}
   ok=Check(MathAbs(StopDistance(20)-3.0)<1e-8,"sma_true_range")&&ok;
   ok=Check(SizeUnits(500,4.86)==1 && SizeUnits(500,5.0)==0,"risk_lot_floor")&&ok;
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
   ok=Check(TargetGrid(4000.005,1)==4000.01 && TargetGrid(4000.005,-1)==4000.0 && GridOK(4000.01)&&!GridOK(4000.005),"conservative_target_grid")&&ok;
   reserve=.25;
   ok=Check(SizeUnits(500,4.70)==0 && SizeUnits(500,4.60)==1,"reserve_lot_floor")&&ok;
   reserve=0;
   ok=Check(OffsetFor((long)D'2026.10.24 12:00:00'*1000)==180 && OffsetFor((long)D'2026.10.26 12:00:00'*1000)==120,"assumed_clock_transition")&&ok;
   clock_mode=1;
   ok=Check(OffsetFor((long)D'2026.10.24 12:00:00'*1000)==ServerUtcOffsetMinutes && OffsetFor((long)D'2026.10.26 12:00:00'*1000)==ServerUtcOffsetMinutes,"explicit_fixed_clock")&&ok;
   clock_mode=2;
   ok=Check(OffsetFor((long)D'2026.10.24 12:00:00'*1000)==AlternateUtcOffsetMinutes,"explicit_alternate_clock")&&ok;
   clock_mode=0;
   ResetDay(day+4*DAY_MS);side=1;units=1;entry=4000;day_cash=500;day_mark_peak=500;day_mark_dd=0;
   MarkEquity(3995,3995.1);
   ok=Check(MathAbs(day_mark_dd-1.016)<1e-8,"marked_equity_includes_cost")&&ok;
   active_day=-1;side=0;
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
int OnInit() {
   if(!MQLInfoInteger(MQL_TESTER)) {
      Print("BR_BLOCKED: standalone tester-only research EA; no account orders");return INIT_FAILED;
   }
   if(Scenario<0||Scenario>11)return INIT_PARAMETERS_INCORRECT;
   Configure();
   if(SelfTestOnly){if(Scenario!=0)return INIT_PARAMETERS_INCORRECT;trail=0;reserve=0;RR=2.0;self_ok=RunSelfTests();return self_ok?INIT_SUCCEEDED:INIT_FAILED;}
   tag=RunTag+"_S"+IntegerToString(Scenario);
   if(_Period!=PERIOD_M5||ServerUtcOffsetMinutes<-840||ServerUtcOffsetMinutes>840||ServerUtcOffsetMinutes%5!=0||AlternateUtcOffsetMinutes<-840||AlternateUtcOffsetMinutes>840||AlternateUtcOffsetMinutes%5!=0||!ValidTag()) {
      Print("BR_BLOCKED: M5 and valid research parameters and unique RunTag required");return INIT_PARAMETERS_INCORRECT;
   }
   if(SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE)!="XAU"||SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT)!="USD"||
      MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE)-100)>1e-8||
      MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)-.01)>1e-8||
      MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP)-.01)>1e-8||MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE)-.01)>1e-8) {
      Print("BR_BLOCKED: incompatible gold contract; no implicit substitution");return INIT_PARAMETERS_INCORRECT;
   }
   string path="BR_"+tag+"_trades.csv",sum="BR_"+tag+"_summary.csv";
   if(FileIsExist(path,FILE_COMMON)||FileIsExist(sum,FILE_COMMON)){Print("BR_BLOCKED: RunTag already used");return INIT_FAILED;}
   report=FileOpen(path,FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ,',');
   if(report==INVALID_HANDLE) return INIT_FAILED;
   if(FileSize(report)!=0){FileClose(report);report=INVALID_HANDLE;return INIT_FAILED;}
   FileWrite(report,"signal_end_utc_ms","observed_utc_ms","entry_utc_ms","exit_utc_ms","side","units_oz","lots",
             "entry","stop","target","exit","net_usd","equity_usd","planned_risk_usd","reason","exit_stop");
   Print("BR_TESTER_STARTED: virtual historical fills only; no native orders; verify real-tick mode and UTC mapping");
   return INIT_SUCCEEDED;
}
void OnTick() {
   if(SelfTestOnly||finished)return;
   MqlTick t;
   if(!SymbolInfoTick(_Symbol,t)) {if(active_day>=0)Invalidate("QUOTE_READ_FAILED");return;}
   Feed(t.time_msc-(long)OffsetFor(t.time_msc)*60000,t.bid,t.ask);
}
double OnTester() {
   if(SelfTestOnly){Print("BR_SELFTEST_RESULT ",self_ok?"PASS":"FAIL");finished=true;return self_ok?1.0:0.0;}
   CommitDay();finished=true;
   summary=FileOpen("BR_"+tag+"_summary.csv",FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ,',');
   if(summary==INVALID_HANDLE){Print("BR_SUMMARY_WRITE_FAILED");return 0;}
   if(FileSize(summary)!=0){FileClose(summary);summary=INVALID_HANDLE;return 0;}
   FileWrite(summary,"scope","initial_usd","final_usd","net_usd","trades","wins","losses","profit_factor","realized_drawdown_pct","admitted_days","rejected_days","signals","sizing_or_expiry_rejects","busy_skips","session_ticks","fixed_offset_input_minutes","scenario","risk","rr","stopout","trail","trend_filter","spread_cap","window","risk_overruns","slip","fee_per_oz","reserve_per_oz","clock_mode","clock_hypothesis","stop_factor","lookback","direction_only","break_buffer_atr","efficiency_min","confirm_second","alternate_offset_input_minutes","size_rejects","margin_rejects","conditional_marked_drawdown_pct");
   FileWrite(summary,"HISTORICAL_VIRTUAL_ONLY",START_CASH,cash,cash-START_CASH,trades,wins,losses,gross_loss>0?gross_win/gross_loss:0,
             max_dd,admitted,rejected_days,total_signals,total_rejects,total_busy,quote_count,ServerUtcOffsetMinutes,Scenario,RISK,RR,STOPOUT,trail,filter,spread_cap,window,risk_overruns,SLIP,FEE_PER_UNIT,reserve,clock_mode,(clock_mode==1?"UNVERIFIED_FIXED_INPUT":(clock_mode==2?"UNVERIFIED_ALTERNATE_INPUT":"UNVERIFIED_OCT25_TRANSITION")),stop_factor,lookback,direction_only,break_buffer,efficiency_min,(int)confirm_second,AlternateUtcOffsetMinutes,total_size_rejects,total_margin_rejects,mark_dd);
   FileClose(summary);summary=INVALID_HANDLE;
   PrintFormat("BR_MATRIX_COMPLETE scenario=%d days=%d rejected=%d ticks=%I64d trades=%d balance=%.6f",Scenario,admitted,rejected_days,quote_count,trades,cash);
   return cash-START_CASH;
}
void OnDeinit(const int reason) {
   if(!finished&&!SelfTestOnly)Print("BR_INCOMPLETE: no completed tester summary; do not treat trade file as certified");
   if(report!=INVALID_HANDLE)FileClose(report);
}
