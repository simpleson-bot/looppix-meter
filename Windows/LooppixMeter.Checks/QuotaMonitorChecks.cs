using LooppixMeter.Core;

static class QuotaMonitorChecks {
    public static void Run(Action<bool,string> check){
        var now=DateTimeOffset.UnixEpoch;
        var monitor=new QuotaMonitor(()=>now);
        var reset=now.AddHours(5);
        var prefs=new Preferences();
        check(prefs.LowQuotaAlerts&&prefs.RecoveryAlerts,"alerts on by default");
        static Preferences Load(string json)=>System.Text.Json.JsonSerializer.Deserialize<Preferences>(json)!;
        check(Load("{}") is {LowQuotaAlerts:true,RecoveryAlerts:true},"old settings enable both alerts");
        check(Load("""{"LowQuotaAlerts":false}""") is {LowQuotaAlerts:false,RecoveryAlerts:true},"keep explicit low opt-out");
        check(Load("""{"RecoveryAlerts":false}""") is {LowQuotaAlerts:true,RecoveryAlerts:false},"keep explicit recovery opt-out");
        check(Load("""{"LowQuotaAlerts":false,"RecoveryAlerts":false}""") is {LowQuotaAlerts:false,RecoveryAlerts:false},"keep both opt-outs");
        QuotaToolStatus Tool(double n,QuotaToolId tool=QuotaToolId.Claude,DateTimeOffset? end=null,double duration=300){
            var s=new Snapshot([new("test","test","test",n,duration,end)],now,false,null);
            return new(tool,tool.DisplayName(),true,false,s.State,s,"","");
        }
        IReadOnlyList<QuotaAlert> Read(double n,DateTimeOffset? end=null,int minutes=1,double duration=300){
            now=now.AddMinutes(minutes);
            return monitor.Observe([Tool(n,end:end,duration:duration)]);
        }
        QuotaEstimate? Estimate()=>monitor.Estimate(QuotaToolId.Claude,"test");
        void Start(){
            monitor=new(()=>now);monitor.Configure(true,true);
            reset=now.AddHours(5);
        }
        check(Read(90).Count+Read(2).Count==0,"default silent");
        using var rules=System.Text.Json.JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"review-rules.json")));
        foreach(var row in rules.RootElement.GetProperty("cycles").EnumerateArray()){
            Start();
            reset=now.AddMinutes(6);
            Read(40,reset);Read(row[0].GetDouble(),reset,2);
            var next=reset.AddHours(5);
            var alerts=Read(row[1].GetDouble(),next,4);
            check(alerts.SingleOrDefault()?.Kind.ToString()==row[2].GetString()&&Read(row[1].GetDouble(),next).Count==0,"cycle "+row);
        }
        foreach(var row in rules.RootElement.GetProperty("drift").EnumerateArray()){
            Start();var zero=now;
            foreach(var r in row[1].EnumerateArray()){
                now=zero.AddMinutes(r[0].GetInt32());
                DateTimeOffset? end=r[2].ValueKind==System.Text.Json.JsonValueKind.Null?null:zero.AddMinutes(r[2].GetInt32());
                var got=monitor.Observe([Tool(r[1].GetDouble(),end:end)]).SingleOrDefault()?.Kind.ToString();
                check(got==r[3].GetString(),$"reset drift, {row[0]}, minute {r[0]}: {got??"nothing"}");
            }
        }
        Start();
        check(Read(18).Count==0&&Read(5).Single().Kind==QuotaAlertKind.Critical,"initial low silent then critical");
        check(Read(6).Count+Read(4).Count==0,"critical jitter silent");
        check(Read(13).Count==0&&Read(14).Single().Kind==QuotaAlertKind.Recovered&&Read(45).Count==0,"ten point rebound once without reset");
        check(Read(3).Single().Kind==QuotaAlertKind.Critical,"both thresholds crossed, critical wins");
        Start();
        check(Read(20.01,reset).Count==0&&Read(20,reset.AddSeconds(3)).Single().Kind==QuotaAlertKind.Low,"raw 20 boundary");
        check(Read(21,reset.AddMinutes(1)).Count+Read(19,reset.AddMinutes(2)).Count==0,"minute drift and repeated crossing");
        check(Read(5,reset).Single().Kind==QuotaAlertKind.Critical&&Read(2,reset).Count==0,"critical exactly once");
        check(Read(100,reset.AddHours(5)).Single().Kind==QuotaAlertKind.Recovered&&Read(99,reset.AddHours(5)).Count==0,"new cycle recovery once");
        check(Read(18,reset.AddHours(5)).Single().Kind==QuotaAlertKind.Low,"new cycle rearms");
        Start();
        check(Read(2).Count==0&&Read(100).Count==0,"no recovery without low");
        Read(19,reset);
        check(Read(45,reset).Single().Kind==QuotaAlertKind.Recovered&&Read(20,reset).Count==0,"same known cycle rebound does not duplicate");
        Start();
        Read(80);monitor.Configure(false,false);Read(40);monitor.Configure(true,true);
        check(Read(15).Count==0,"switch on baselines");
        monitor.Configure(true,false);Read(12);
        check(Read(4).Single().Kind==QuotaAlertKind.Critical&&Read(100).Count==0,"recovery disabled");
        foreach(var reason in new[]{"sleep","disabled","offline","stale","age"}){
            Start();Read(80,reset);Read(20,reset);
            if(reason=="sleep")monitor.Pause();
            else if(reason!="age"){
                var state=reason=="offline"?MeterState.Offline:reason=="disabled"?MeterState.Disabled:MeterState.Stale;
                monitor.Observe([Tool(70) with{State=state}]);
            }
            check(Read(4,reset,reason=="age"?10:1).Count==0,reason+" first reading only");
            check(Read(80,reset).Single().Kind==QuotaAlertKind.Recovered&&Read(18,reset).Count==0,reason+" keeps prior low");
        }
        Start();Read(25,reset);
        var missing=Tool(3) with {State=MeterState.Incomplete,Snapshot=new([],now,false,null,true)};
        check(monitor.Observe([missing]).Count==0&&monitor.Observe([Tool(4)],preview:true).Count==0&&
            monitor.Observe([Tool(1) with{State=MeterState.Unavailable}]).Count==0,"missing failure and preview silent");
        check(Read(20,reset).Single().Kind==QuotaAlertKind.Low,"observations preserved");
        now=now.AddMinutes(1);
        check(monitor.Observe([Tool(6,end:reset) with{State=MeterState.Incomplete}]).Count==0&&Read(5,reset).Count==1,"present incomplete window tracked");
        Start();
        QuotaToolStatus[] All(double n)=>Enum.GetValues<QuotaToolId>().Select(t=>Tool(n,t)).ToArray();
        monitor.Observe(All(90));now=now.AddMinutes(1);
        var batch=monitor.Observe(All(1));
        check(batch.Count==3&&batch.All(a=>a.Kind==QuotaAlertKind.Critical)&&monitor.Observe(All(1)).Count==0,"all tools one batch, duplicate ignored");
        Start();Read(40);
        monitor.DeliveryFailed(Read(18));
        check(Read(100).Count==0,"rejected first send does not enable recovery");
        Read(18);monitor.DeliveryFailed(Read(4));
        check(Read(80).Single().Kind==QuotaAlertKind.Recovered,"rejected second send preserves previous notification");
        Start();Read(23);Read(22,minutes:7);Read(20,minutes:7);
        check(Estimate()==null,"14 minutes insufficient");
        Read(20);
        check(Estimate() is {} e&&e.RunsOutAt==now.AddMinutes(100)&&e.PercentPerMinute==.2,"three points 15 minutes at 3 percent");
        Read(21);check(Estimate()==null,"increase clears samples");
        Start();Read(25);Read(23,minutes:8);Read(22.1,minutes:8);
        check(Estimate()==null,"under three percent");
        Start();Read(25);Read(21,minutes:15);
        check(Estimate()==null,"two samples cannot forecast");
        Start();Read(25);Read(23,minutes:8);Read(21,minutes:8);
        check(Estimate()!=null,"valid forecast");
        now=now.AddMinutes(10);check(Estimate()==null,"stale hides forecast");
        Read(18);check(Estimate()==null,"expired gap clears samples");
        Start();Read(25,reset);Read(23,reset,8);Read(21,reset,8);Read(20,reset.AddHours(5));
        check(Estimate()==null,"new cycle clears samples");
        Start();var soon=now.AddMinutes(25);
        Read(25,soon);Read(23,soon,8);Read(21,soon,8);
        check(Estimate()==null,"depletion after reset hidden");
        Start();Read(25,duration:10080);Read(23,minutes:8,duration:10080);Read(19,minutes:8,duration:10080);
        check(Estimate()==null,"weekly excluded");
        Start();Read(80);Read(55,minutes:8);Read(54,minutes:8);Read(54,minutes:8);Read(53,minutes:8);
        check(Estimate()==null,"drop outside 30 minute window excluded");
        Read(42);check(Estimate()!=null,"fresh acceleration");
        monitor.Pause();check(Estimate()==null,"disabled hides estimate");
    }
}
