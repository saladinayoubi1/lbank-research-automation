#property strict
#property description "Read-only demo contract terms audit; never sends orders"
void OnStart()
{
   if(MQLInfoInteger(MQL_TESTER))return;
   for(int i=0;i<30&&!IsStopped()&&!TerminalInfoInteger(TERMINAL_CONNECTED);i++)Sleep(1000);
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)||AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO||
      AccountInfoString(ACCOUNT_SERVER)!="MetaQuotes-Demo"||AccountInfoString(ACCOUNT_CURRENCY)!="USD")return;
   string n="XAUUSD",p="BR_MQDEMO_TERMS_20261129_01.csv";
   if(!SymbolSelect(n,true)||FileIsExist(p,FILE_COMMON))return;
   int f=FileOpen(p,FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ,',');
   if(f==INVALID_HANDLE)return;
   if(FileSize(f)!=0){FileClose(f);return;}
   FileWrite(f,"key","value");
   FileWrite(f,"scope","CURRENT_DEMO_READ_ONLY");
   FileWrite(f,"server",AccountInfoString(ACCOUNT_SERVER));
   FileWrite(f,"leverage",AccountInfoInteger(ACCOUNT_LEVERAGE));
   FileWrite(f,"balance",AccountInfoDouble(ACCOUNT_BALANCE));
   FileWrite(f,"stopout_mode",EnumToString((ENUM_ACCOUNT_STOPOUT_MODE)AccountInfoInteger(ACCOUNT_MARGIN_SO_MODE)));
   FileWrite(f,"stopout",AccountInfoDouble(ACCOUNT_MARGIN_SO_SO));
   FileWrite(f,"margin_call",AccountInfoDouble(ACCOUNT_MARGIN_SO_CALL));
   FileWrite(f,"calc_mode",EnumToString((ENUM_SYMBOL_CALC_MODE)SymbolInfoInteger(n,SYMBOL_TRADE_CALC_MODE)));
   FileWrite(f,"contract",SymbolInfoDouble(n,SYMBOL_TRADE_CONTRACT_SIZE));
   FileWrite(f,"tick_size",SymbolInfoDouble(n,SYMBOL_TRADE_TICK_SIZE));
   FileWrite(f,"volume_min",SymbolInfoDouble(n,SYMBOL_VOLUME_MIN));
   FileWrite(f,"volume_step",SymbolInfoDouble(n,SYMBOL_VOLUME_STEP));
   FileWrite(f,"initial_margin",SymbolInfoDouble(n,SYMBOL_MARGIN_INITIAL));
   double a=0,b=0,m=0;
   bool ok=SymbolInfoMarginRate(n,ORDER_TYPE_BUY,a,b);
   FileWrite(f,"buy_margin_rate_ok",ok);FileWrite(f,"buy_margin_initial_rate",a);
   ok=OrderCalcMargin(ORDER_TYPE_BUY,n,.01,4000,m);
   FileWrite(f,"buy_margin_calc_ok",ok);FileWrite(f,"buy_margin_001_at_4000",m);
   m=0;ok=OrderCalcMargin(ORDER_TYPE_SELL,n,.01,4000,m);
   FileWrite(f,"sell_margin_calc_ok",ok);FileWrite(f,"sell_margin_001_at_4000",m);
   FileWrite(f,"observed_offset_seconds",(long)TimeTradeServer()-(long)TimeGMT());
   FileWrite(f,"historical_offset_verified",false);
   FileWrite(f,"commission_verified",false);
   FileWrite(f,"complete",true);FileFlush(f);FileClose(f);
   Print("BR_MQDEMO_TERMS_COMPLETE");
}
