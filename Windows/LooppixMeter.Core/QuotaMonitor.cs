namespace LooppixMeter.Core;

public enum QuotaAlertKind { Low, Critical, Recovered }
public sealed record QuotaEstimate(DateTimeOffset SampledAt,DateTimeOffset RunsOutAt,double PercentPerMinute);
public sealed record QuotaAlert(QuotaToolId Tool,QuotaWindow Window,QuotaAlertKind Kind,QuotaEstimate? Estimate);

// One monitor per running application. All observations are serialized on the UI dispatcher.
public sealed class QuotaMonitor(Func<DateTimeOffset>? clock=null) {
    readonly Func<DateTimeOffset> now=clock??(()=>DateTimeOffset.Now);
    readonly Dictionary<(QuotaToolId Tool,string Id),History> histories=[];
    sealed class History {
        public DateTimeOffset? Reset,Last;
        public double Remaining,Lowest;
        public bool Low,Critical,Recoverable,PreviouslyNotified,Baseline=true,Visible;
        public readonly List<(DateTimeOffset At,double Remaining)> Samples=[];
        public QuotaEstimate? Estimate;
        public void Pause(){
            Baseline=true;Visible=false;Samples.Clear();Estimate=null;
        }
    }
    bool low,recovery;
    public void Configure(bool lowEnabled,bool recoveryEnabled){
        if(low!=lowEnabled||recovery!=recoveryEnabled)
            foreach(var h in histories.Values)h.Baseline=true;
        low=lowEnabled;recovery=recoveryEnabled;
    }
    public void Pause(QuotaToolId? tool=null){
        foreach(var (key,h) in histories)if(tool==null||key.Tool==tool)h.Pause();
    }
    public void Forget(QuotaToolId tool){
        foreach(var key in histories.Keys.Where(k=>k.Tool==tool).ToArray())histories.Remove(key);
    }
    // A rejected first send must not lead to an unsolicited recovery later.
    public void DeliveryFailed(IReadOnlyList<QuotaAlert> batch){
        foreach(var a in batch)if(a.Kind!=QuotaAlertKind.Recovered&&histories.TryGetValue((a.Tool,a.Window.Id),out var h))
            h.Recoverable=h.PreviouslyNotified;
    }
    public QuotaEstimate? Estimate(QuotaToolId tool,string windowId){
        var at=now();
        if(!histories.TryGetValue((tool,windowId),out var h)||!h.Visible||h.Estimate is not {} e||
            at<e.SampledAt||at-e.SampledAt>=TimeSpan.FromMinutes(10)||at>=e.RunsOutAt||at>=h.Reset)return null;
        return e;
    }
    public IReadOnlyList<QuotaAlert> Observe(IEnumerable<QuotaToolStatus> tools,bool preview=false){
        if(preview)return [];
        var at=now();
        List<QuotaAlert> alerts=[];
        foreach(var t in tools){
            if(t.Busy)continue;
            foreach(var (key,h) in histories)if(key.Tool==t.Id)h.Visible=false;
            if(!t.Enabled||t.State is MeterState.Stale or MeterState.Offline or MeterState.Disabled){Pause(t.Id);continue;}
            if(!(t.State.IsQuota()||t.State==MeterState.Incomplete)||t.Snapshot is not {Unknown:false} s)continue;
            if(!s.Fresh(at)){Pause(t.Id);continue;}
            foreach(var w in s.Windows){
                if(w.Remaining is not (>=0 and <=100)||w.ResetsAt<=at)continue;
                var key=(t.Id,w.Id);
                if(!histories.TryGetValue(key,out var h))histories.Add(key,h=new());
                h.Visible=true;
                if(h.Last==s.FetchedAt)continue;
                var kind=Record(h,w,s.FetchedAt);
                if(kind is {} k)alerts.Add(new(t.Id,w,k,Estimate(t.Id,w.Id)));
            }
        }
        return alerts;
    }
    QuotaAlertKind? Record(History h,QuotaWindow w,DateTimeOffset at){
        var value=w.Remaining;
        var baseline=h.Baseline||h.Last is not {} last||at<last||at-last>=TimeSpan.FromMinutes(10);
        // Keep the original reset as an anchor so small changes never accumulate into a moving threshold.
        // A reset that has only moved a little and is still ahead belongs to the same cycle, even once the anchor has passed.
        var resetChanged=h.Reset is {} old&&(w.ResetsAt is {} next&&next>at?next-old>TimeSpan.FromMinutes(2):at>=old);
        var rebound=h.Last!=null&&value-h.Lowest>=10;
        var newCycle=resetChanged||(h.Reset==null&&w.ResetsAt==null&&rebound);
        var recovered=h.Recoverable&&(newCycle||rebound);
        if(newCycle||rebound){
            h.Recoverable=false;h.Lowest=value;
            if(newCycle){h.Low=h.Critical=false;h.Reset=null;}
        }
        if(h.Last==null||value<h.Lowest)h.Lowest=value;
        h.Reset??=w.ResetsAt;
        if(newCycle||value>h.Remaining||at<h.Last||at-h.Last>=TimeSpan.FromMinutes(10))h.Samples.Clear();
        h.Estimate=Sample(h,w,at);
        var previous=resetChanged?100:h.Remaining;
        h.Last=at;h.Remaining=value;h.Baseline=false;
        if(baseline)return null;
        if(recovered&&recovery&&value>0&&(!resetChanged||value>20))return QuotaAlertKind.Recovered;
        if(!low)return null;
        h.PreviouslyNotified=h.Recoverable;
        if(!h.Critical&&previous>5&&value<=5){
            h.Low=h.Critical=h.Recoverable=true;
            return QuotaAlertKind.Critical;
        }
        if(!h.Low&&previous>20&&value<=20){
            h.Low=h.Recoverable=true;
            return QuotaAlertKind.Low;
        }
        return null;
    }
    static QuotaEstimate? Sample(History h,QuotaWindow w,DateTimeOffset at){
        var samples=h.Samples;
        if(w.Minutes!=300||w.Remaining<=0){samples.Clear();return null;}
        samples.RemoveAll(s=>at-s.At>TimeSpan.FromMinutes(30));
        samples.Add((at,w.Remaining));
        var first=samples[0];
        var minutes=(at-first.At).TotalMinutes;
        var used=first.Remaining-w.Remaining;
        if(samples.Count<3||minutes<15||used<3)return null;
        var speed=used/minutes;
        var end=at.AddMinutes(w.Remaining/speed);
        return end>(w.ResetsAt??h.Reset)?null:new(at,end,speed);
    }
}
