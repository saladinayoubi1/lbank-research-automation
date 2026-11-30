// NEXUS shared portfolio native historical replay. No account orders. QA only.
#property strict
#property version "1.20"
input string RunTag="NEXUS_SHARED_V3";
input int Scenario=0; // Paired normal/stress: 0/1 fixed .35; 2/3 fixed .40; 4/5 adaptive spread reserve.
input bool SelfTestOnly=false;
#define DAY 86400000
#define START 21600000
#define END 64800000
#define CUTOFF 63000000
#define FLAT 64500000
#define BAR 300000
#define GAP 60000
const double INITIAL=500,TRADE_RISK=.01,PORT_RISK=.02,DAILY=.03,WEEKLY=.06,DD_LIMIT=.10,MARGIN=.01;
double reserve=.25;
bool stressed=false,reverse_priority=false,adaptive=false;
double EntryReserve(double bid,double ask){return adaptive?MathMax(.25,2.0*(ask-bid)) : reserve;}
double fee=.07,slip=.01,cash=500,peak=500,dd=0,day_base=500,week_base=500;
double max_admit_risk=0,max_admit_trade_risk=0,min_equity=500;
bool day_block=false,week_block=false,permanent=false,bad=false,unresolved=false,fixture=false,self_ok=false;
int daily_halts=0,weekly_halts=0,dd_halts=0,skips=0,days=0,slot=-1,overruns=0,events=0,violations=0,unresolved_count=0;
long day=-1,week=-1,last=-1,period_day=-1;
int journal=INVALID_HANDLE;
struct B {double hi,lo,c;};
B bars[144];
struct Position {int side,qty,pending;long signal,observed,entered;double dist,entry,stop,target,best,planned;};
Position p[2];
int signals[2],rejects[2],closed[2],wins[2],busy[2];
double pnl[2],grosswin[2],grossloss[2];
string reason="";
double P(double x){return NormalizeDouble(x,3);}
string Name(int k){return k==0?"DONCHIAN":"BOLLINGER";}
bool Enabled(int k){return k>=0&&k<2;}
double RiskUsed(){double v=0;for(int k=0;k<2;k++)if(p[k].side!=0)v+=p[k].planned;return v;}
double MarginUsed(){double v=0;for(int k=0;k<2;k++)if(p[k].side!=0)v+=p[k].qty*p[k].entry*MARGIN;return v;}
double Equity(double bid,double ask){double v=cash;for(int k=0;k<2;k++)if(p[k].side!=0)v+=p[k].qty*(p[k].side*((p[k].side>0?bid:ask)-p[k].entry)-fee-slip);return v;}
void Event(string kind,long ms,int k,string why,double price,double net,double eq){
 if(fixture)return;
 if(journal==INVALID_HANDLE){permanent=true;violations++;return;}
 ResetLastError();
 uint n=FileWrite(journal,++events,ms,kind,k<0?"PORTFOLIO":Name(k),why,k<0?0:p[k].side,k<0?0:p[k].qty,
 k<0?0:p[k].entry,k<0?0:p[k].stop,k<0?0:p[k].target,price,net,cash,eq,RiskUsed(),MarginUsed(),k<0?0:p[k].planned);
 FileFlush(journal);
 if(n==0||GetLastError()!=0){permanent=true;violations++;}
}
void Close(int k,long ms,double price,string why,double bid,double ask){
 double net=P(p[k].qty*(p[k].side*(price-p[k].entry)-fee));
 cash=P(cash+net);pnl[k]=P(pnl[k]+net);closed[k]++;if(net>0){wins[k]++;grosswin[k]+=net;}else grossloss[k]-=net;
 if(-net>p[k].planned+1e-7)overruns++;
 // Journal uses pre-clear position and portfolio cash after close; equity excluding that position.
 double eq=Equity(bid,ask)-p[k].qty*(p[k].side*((p[k].side>0?bid:ask)-p[k].entry)-fee-slip);
 Event("CLOSE",ms,k,why,price,net,eq);
 p[k].side=0;p[k].qty=0;p[k].planned=0;
}
void Flatten(long ms,double bid,double ask,string why){for(int k=0;k<2;k++){p[k].pending=0;if(p[k].side!=0)Close(k,ms,P((p[k].side>0?bid:ask)-p[k].side*slip),why,bid,ask);}}
void UpdateLimits(long ms,double bid,double ask){
 double eq=Equity(bid,ask);peak=MathMax(peak,eq);min_equity=MathMin(min_equity,eq);dd=MathMax(dd,100*(peak-eq)/peak);
 if(!permanent&&eq<=peak*(1-DD_LIMIT)){permanent=true;dd_halts++;reason="DRAWDOWN_HALT";Flatten(ms,bid,ask,reason);Event("HALT",ms,-1,reason,0,0,cash);return;}
 if(!week_block&&eq<=week_base*(1-WEEKLY)){week_block=true;weekly_halts++;Flatten(ms,bid,ask,"WEEKLY_LIMIT");Event("BLOCK",ms,-1,"WEEKLY_LIMIT",0,0,cash);}
 if(!day_block&&Equity(bid,ask)<=day_base*(1-DAILY)){day_block=true;daily_halts++;Flatten(ms,bid,ask,"DAILY_LIMIT");Event("BLOCK",ms,-1,"DAILY_LIMIT",0,0,cash);}
 if(MarginUsed()>0&&Equity(bid,ask)<=MarginUsed()*.30)Flatten(ms,bid,ask,"PORTFOLIO_MARGIN_STOP");
}
long WeekOf(long d){return (d/DAY+3)/7;}
void ResetPeriod(long d){if(period_day!=d){period_day=d;day_base=cash;day_block=false;}long w=WeekOf(d);if(week!=w){week=w;week_base=cash;week_block=false;}}
void Fault(long ms,string why){
 if(bad||permanent)return;bad=true;skips++;for(int k=0;k<2;k++)p[k].pending=0;
 if(RiskUsed()>0){unresolved=true;unresolved_count++;permanent=true;reason=why;Event("UNRESOLVED",ms,-1,why,0,0,cash);}
 else Event("SKIP",ms,-1,why,0,0,cash);
}
void EndDay(long ms){if(day<0)return;if(RiskUsed()>0)Fault(ms,"UNRESOLVED_SESSION_END");else if(!bad&&(slot!=143||day+END-last>GAP))Fault(ms,"INCOMPLETE_SESSION_END");day=-1;for(int k=0;k<2;k++)p[k].pending=0;}
double Z(int i){if(i<19)return 0;double m=0,v=0;for(int j=i-19;j<=i;j++)m+=bars[j].c;m/=20;for(int j=i-19;j<=i;j++)v+=MathPow(bars[j].c-m,2);return v>0?(bars[i].c-m)/MathSqrt(v/20):0;}
int Signal(int k,int i){
 if(k==0){if(i<41)return 0;double hi=bars[i-41].hi;for(int j=i-40;j<i-1;j++)hi=MathMax(hi,bars[j].hi);return bars[i-1].c>hi&&bars[i].c>hi?1:0;}
 if(i<24)return 0;double a=Z(i-1),b=Z(i);int side=a<-2&&b>=-2?1:(a>2&&b<=2?-1:0);if(side==0)return 0;
 double travel=0;for(int j=i-9;j<=i;j++)travel+=MathAbs(bars[j].c-bars[j-1].c);double drift=side*(bars[i].c-bars[i-10].c);
 return travel==0||drift>=0||-drift/travel<=.65?side:0;
}
double Distance(int i){if(i<14)return 0;double v=0;for(int j=i-13;j<=i;j++)v+=MathMax(bars[j].hi-bars[j].lo,MathMax(MathAbs(bars[j].hi-bars[j-1].c),MathAbs(bars[j].lo-bars[j-1].c)));return MathCeil(1.5*v/14*100)/100;}
int Size(double eq,double unit_risk,double used,double unit_margin,double used_margin){
 if(eq<=0||unit_risk<=0||unit_margin<=0)return 0;
 double budget=MathMin(eq*TRADE_RISK,eq*PORT_RISK-used);
 return (int)MathMax(0,MathMin(1000,MathMin(MathFloor(budget/unit_risk+1e-9),MathFloor((eq-used_margin)/unit_margin+1e-9))));
}
void Protect(int k,long ms,double bid,double ask){
 if(p[k].side==0)return;int s=p[k].side;double mark=s>0?bid:ask;
 if(s*(mark-p[k].stop)<=0){Close(k,ms,P(mark-s*slip),ms==p[k].entered?"ENTRY_STOP":"STOP",bid,ask);return;}
 if(ms==p[k].entered)return;
 if(s*(mark-p[k].target)>=0){Close(k,ms,p[k].target,"TARGET",bid,ask);return;}
 if(ms>=day+FLAT){Close(k,ms,P(mark-s*slip),"SESSION_FLAT",bid,ask);return;}
 if(k==1){if(s*(mark-p[k].best)>0)p[k].best=mark;double r=s*(p[k].best-p[k].entry)/p[k].dist;
 if(r>=1){double next=P(p[k].entry+s*(MathFloor(r)-1)*p[k].dist);if(s*(next-p[k].stop)>0&&s*(mark-next)>0)p[k].stop=next;}}
}
void TryOpen(int k,long ms,double bid,double ask){
 if(!p[k].pending||ms<=p[k].observed)return;int s=p[k].pending;p[k].pending=0;
 if(permanent||day_block||week_block||bad||p[k].side||ms>=day+CUTOFF){rejects[k]++;return;}
 double entry=P(s>0?ask+slip:bid-slip),eq=Equity(bid,ask),ur=p[k].dist+slip+fee+EntryReserve(bid,ask),used=RiskUsed(),margin=MarginUsed();
 // Include immediate spread/fee mark loss in admission checks; decrement until both post-fill constraints pass.
 int q=Size(eq,ur,used,entry*MARGIN,margin);
 double loss= s*(entry-(s>0?bid:ask))+fee+slip;
 while(q>0&&(q*ur>(eq-q*loss)*TRADE_RISK+1e-7||used+q*ur>(eq-q*loss)*PORT_RISK+1e-7||margin+q*entry*MARGIN>eq-q*loss+1e-7))q--;
 if(q<1){rejects[k]++;return;}
 p[k].side=s;p[k].qty=q;p[k].entry=entry;p[k].entered=ms;p[k].best=entry;p[k].stop=P(entry-s*p[k].dist);
 double target=entry+s*(k==0?2.5:2.0)*p[k].dist;
 p[k].target=NormalizeDouble((s>0?MathCeil(target*100-1e-7):MathFloor(target*100+1e-7))/100,2);p[k].planned=q*ur;
 double post=Equity(bid,ask);max_admit_risk=MathMax(max_admit_risk,RiskUsed()/post);max_admit_trade_risk=MathMax(max_admit_trade_risk,p[k].planned/post);
 if(p[k].planned>post*TRADE_RISK+1e-7||RiskUsed()>post*PORT_RISK+1e-7||MarginUsed()>post+1e-7)violations++;
 Event("OPEN",ms,k,"SHARED_ADMISSION",entry,0,post);Protect(k,ms,bid,ask);UpdateLimits(ms,bid,ask);
}
void Feed(long ms,double bid,double ask){
 if(permanent)return;long d=(ms/DAY)*DAY,tod=ms-d;
 if(day>=0&&(day!=d||tod>=END))EndDay(ms);
 if(permanent||tod<START||tod>=END)return;
 if(day<0){day=d;days++;bad=false;slot=-1;last=-1;ResetPeriod(d);}
 if(bad)return;
 if(!MathIsValidNumber(bid)||!MathIsValidNumber(ask)||bid<=0||ask<bid||MathAbs(bid*100-MathRound(bid*100))>1e-6||MathAbs(ask*100-MathRound(ask*100))>1e-6){Fault(ms,"BAD_QUOTE");return;}
 if(last>=0&&(ms<last||ms-last>GAP)){Fault(ms,"TICK_GAP");return;}
 int k=(int)((tod-START)/BAR);
 if((slot<0&&(k!=0||tod-START>GAP))||(k!=slot&&k!=slot+1)){Fault(ms,"BAR_GAP");return;}
 bool was[2];for(int i=0;i<2;i++)was[i]=p[i].side!=0||p[i].pending!=0;
 // Same timestamp deterministic: exits, portfolio gates, then Donchian before Bollinger.
 for(int i=0;i<2;i++)Protect(i,ms,bid,ask);UpdateLimits(ms,bid,ask);
 if(permanent)return;for(int i=0;i<2;i++)TryOpen(reverse_priority?1-i:i,ms,bid,ask);
 if(permanent)return;
 if(k!=slot){if(slot>=0&&tod<CUTOFF&&!day_block&&!week_block){for(int i=0;i<2;i++)if(Enabled(i)){int s=Signal(i,slot);if(s){signals[i]++;if(was[i]||p[i].side||p[i].pending)busy[i]++;else{p[i].dist=Distance(slot);if(p[i].dist>0){p[i].pending=s;p[i].observed=ms;p[i].signal=d+START+(long)(slot+1)*BAR;}}}}}
 slot=k;bars[k].hi=bid;bars[k].lo=bid;bars[k].c=bid;
 }else{bars[k].hi=MathMax(bars[k].hi,bid);bars[k].lo=MathMin(bars[k].lo,bid);bars[k].c=bid;}
 last=ms;
}
bool Check(bool c,string name){Print("SHARED_SELFTEST ",c?"PASS ":"FAIL ",name);return c;}
bool Test(){
 fixture=true;bool ok=true;
 adaptive=true;ok=Check(MathAbs(EntryReserve(4000,4000.10)-.25)<1e-8,"adaptive_floor")&&ok;
 ok=Check(MathAbs(EntryReserve(4000,4000.30)-.60)<1e-8,"adaptive_spread")&&ok;
 adaptive=false;reserve=.35;ok=Check(MathAbs(EntryReserve(4000,4000.30)-.35)<1e-8,"fixed_reserve")&&ok;reserve=.25;
 ok=Check(Size(500,2.5,0,40,0)==2,"one_percent")&&ok;
 ok=Check(Size(500,2.5,8,40,80)==0,"aggregate_risk")&&ok;
 ok=Check(Size(500,2.5,0,40,480)==0,"shared_margin")&&ok;
 ok=Check(Size(500,5.01,0,40,0)==0,"minimum_ounce")&&ok;
 for(int i=0;i<144;i++){bars[i].hi=100;bars[i].lo=100;bars[i].c=100;}bars[40].c=101;bars[41].c=101;
 ok=Check(Signal(0,41)==1,"donchian_confirmation")&&ok;bars[41].c=100;ok=Check(Signal(0,41)==0,"donchian_failed_confirmation")&&ok;
 day=(long)DAY*20000;ResetPeriod(day);long ms=day+START+1;p[0].pending=1;p[0].observed=ms-1;p[0].dist=2;TryOpen(0,ms,4000,4000.1);
 p[1].pending=1;p[1].observed=ms-1;p[1].dist=2;TryOpen(1,ms,4000,4000.1);
 ok=Check(p[0].qty==2&&p[1].qty==2&&RiskUsed()<=Equity(4000,4000.1)*PORT_RISK,"shared_two_entries")&&ok;
 Protect(0,ms+1,4005.2,4005.3);Protect(1,ms+1,4005.2,4005.3);
 ok=Check(closed[0]==1&&closed[1]==1&&MathAbs(cash-500-pnl[0]-pnl[1])<1e-6,"single_cash_and_attribution")&&ok;
 double save=cash;Fault(ms+2,"fixture_flat_gap");ok=Check(cash==save&&!permanent,"no_rollback")&&ok;
 bad=false;day_block=false;week_block=false;p[0].pending=1;p[0].observed=ms+2;p[0].dist=2;TryOpen(0,ms+3,4000,4000.1);Fault(ms+4,"fixture_open_gap");
 ok=Check(permanent&&unresolved&&p[0].qty>0&&cash==save,"unresolved_halt")&&ok;
 permanent=false;unresolved=false;bad=false;p[0].side=0;p[0].qty=0;cash=485;peak=500;day_base=500;week_base=500;UpdateLimits(ms+5,4000,4000.1);
 ok=Check(day_block,"daily_limit")&&ok;cash=470;UpdateLimits(ms+6,4000,4000.1);ok=Check(week_block,"weekly_limit")&&ok;cash=450;UpdateLimits(ms+7,4000,4000.1);ok=Check(permanent,"peak_drawdown_halt")&&ok;
 return ok;
}
int OnInit(){
 if(!MQLInfoInteger(MQL_TESTER))return INIT_FAILED;
 if(SelfTestOnly&&MQLInfoInteger(MQL_OPTIMIZATION))return INIT_FAILED;
 if(SelfTestOnly){self_ok=Test();return self_ok?INIT_SUCCEEDED:INIT_FAILED;}
 if(Scenario<0||Scenario>5||_Period!=PERIOD_M5||SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE)!="XAU"||SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT)!="USD"||MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE)-100)>1e-8||MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)-.01)>1e-8||MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP)-.01)>1e-8||MathAbs(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE)-.01)>1e-8)return INIT_FAILED;
 stressed=(Scenario%2==1);reverse_priority=false;adaptive=(Scenario>=4);reserve=(Scenario<2)?.35:(Scenario<4?.40:.25);
 if(stressed){fee=.14;slip=.02;}
 string path="SHARED_"+RunTag+"_S"+IntegerToString(Scenario)+"_events.csv";if(FileIsExist(path,FILE_COMMON)||FileIsExist("SHARED_"+RunTag+"_S"+IntegerToString(Scenario)+"_summary.csv",FILE_COMMON))return INIT_FAILED;
 journal=FileOpen(path,FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ,',');if(journal==INVALID_HANDLE||FileSize(journal)!=0)return INIT_FAILED;
 FileWrite(journal,"seq","utc_ms","event","strategy","reason","side","qty","entry","stop","target","price","net","cash","equity","reserved_risk","margin","planned");FileFlush(journal);return INIT_SUCCEEDED;
}
void OnTick(){if(SelfTestOnly||permanent)return;MqlTick t;if(!SymbolInfoTick(_Symbol,t))return;int offset=stressed?120:(t.time_msc<(long)D'2026.10.25 04:00:00'*1000?180:120);Feed(t.time_msc-(long)offset*60000,t.bid,t.ask);}
double OnTester(){if(SelfTestOnly){Print("SHARED_SELFTEST_RESULT ",self_ok?"PASS":"FAIL");return self_ok?1:0;}EndDay(last);return cash-INITIAL;}
void OnDeinit(const int why){
 if(journal==INVALID_HANDLE)return;EndDay(last);FileClose(journal);string path="SHARED_"+RunTag+"_S"+IntegerToString(Scenario)+"_summary.csv";if(FileIsExist(path,FILE_COMMON))return;
 int h=FileOpen(path,FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON,',');if(h==INVALID_HANDLE)return;
 FileWrite(h,"scenario","cash","net","marked_dd_pct","days","skips","daily_halts","weekly_halts","dd_halts","unresolved","violations","overruns","max_admit_risk_pct","max_admit_trade_risk_pct","don_trades","don_net","don_wins","don_signals","don_rejects","boll_trades","boll_net","boll_wins","boll_signals","boll_rejects","min_equity","reason");
 FileWrite(h,Scenario,cash,cash-INITIAL,dd,days,skips,daily_halts,weekly_halts,dd_halts,unresolved_count,violations,overruns,100*max_admit_risk,100*max_admit_trade_risk,closed[0],pnl[0],wins[0],signals[0],rejects[0],closed[1],pnl[1],wins[1],signals[1],rejects[1],min_equity,reason);
 FileClose(h);
}
