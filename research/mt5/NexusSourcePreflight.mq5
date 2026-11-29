#property strict
#property script_show_inputs
#property description "Read-only native MT5 source preflight; no credentials or orders"
input string ReceiptTag="NEXUS_SOURCE_CHECK_01";
void OnStart()
{
   if(MQLInfoInteger(MQL_TESTER))return;
   if(StringLen(ReceiptTag)<1||StringLen(ReceiptTag)>64)return;
   for(int i=0;i<StringLen(ReceiptTag);i++){
      ushort c=StringGetCharacter(ReceiptTag,i);
      if(!((c>=48&&c<=57)||(c>=65&&c<=90)||(c>=97&&c<=122)||c==95))return;
   }
   string path="BR_PREFLIGHT_"+ReceiptTag+".csv";
   if(FileIsExist(path,FILE_COMMON)){Print("BR_PREFLIGHT_BLOCKED receipt exists");return;}
   int f=FileOpen(path,FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ,',');
   if(f==INVALID_HANDLE)return;
   if(FileSize(f)!=0){FileClose(f);return;}
   bool connected=(bool)TerminalInfoInteger(TERMINAL_CONNECTED);
   bool account=AccountInfoInteger(ACCOUNT_LOGIN)>0;
   bool demo=account&&AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO;
   string currency=account?AccountInfoString(ACCOUNT_CURRENCY):"";
   FileWrite(f,"key","value");
   FileWrite(f,"scope","READ_ONLY_NO_ORDERS");
   FileWrite(f,"utc",TimeToString(TimeGMT(),TIME_DATE|TIME_SECONDS));
   FileWrite(f,"connected",connected);
   FileWrite(f,"account_present",account);
   FileWrite(f,"demo",demo);
   FileWrite(f,"currency",currency);
   FileWrite(f,"server",demo?AccountInfoString(ACCOUNT_SERVER):"");
   FileWrite(f,"terminal_trade_allowed",TerminalInfoInteger(TERMINAL_TRADE_ALLOWED));
   FileWrite(f,"account_trade_allowed",account?AccountInfoInteger(ACCOUNT_TRADE_ALLOWED):0);
   FileWrite(f,"server_utc_offset_observed_seconds",connected?(long)TimeTradeServer()-(long)TimeGMT():0);
   FileWrite(f,"offset_verified",false);
   int gold=0;
   if(connected&&demo&&currency=="USD"){
      for(int i=0;i<SymbolsTotal(false);i++){
         string n=SymbolName(i,false);
         if(n==""||SymbolInfoInteger(n,SYMBOL_CUSTOM))continue;
         if(SymbolInfoString(n,SYMBOL_CURRENCY_BASE)!="XAU"||SymbolInfoString(n,SYMBOL_CURRENCY_PROFIT)!="USD")continue;
         gold++;
         string p="gold_"+IntegerToString(gold)+"_";
         FileWrite(f,p+"symbol",n);
         FileWrite(f,p+"contract",SymbolInfoDouble(n,SYMBOL_TRADE_CONTRACT_SIZE));
         FileWrite(f,p+"min_lot",SymbolInfoDouble(n,SYMBOL_VOLUME_MIN));
         FileWrite(f,p+"lot_step",SymbolInfoDouble(n,SYMBOL_VOLUME_STEP));
         FileWrite(f,p+"max_lot",SymbolInfoDouble(n,SYMBOL_VOLUME_MAX));
         FileWrite(f,p+"tick_size",SymbolInfoDouble(n,SYMBOL_TRADE_TICK_SIZE));
         MqlTick t;
         bool quote=SymbolInfoTick(n,t)&&t.bid>0&&t.ask>=t.bid&&t.time_msc>0;
         FileWrite(f,p+"cached_quote_present",quote);
         if(quote)FileWrite(f,p+"server_tick_time_ms",t.time_msc);
      }
   }
   FileWrite(f,"native_gold_candidates",gold);
   FileWrite(f,"source_qualified",false);
   FileWrite(f,"complete",true);
   FileFlush(f);FileClose(f);
   Print("BR_PREFLIGHT_DONE ",path," connected=",connected," demo=",demo," gold=",gold);
}
