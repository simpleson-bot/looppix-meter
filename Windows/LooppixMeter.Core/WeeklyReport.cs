using System.Globalization;
namespace LooppixMeter.Core;

public enum WeeklyReportStatus { Ready, NoData }

public sealed record WeeklyReportDay(DateOnly Date,string WeekdayLabel,long Tokens,bool IsPeak) {
    public string TokensText=>WeeklyNumbers.Format(Tokens);
}

// Never stores full directory paths, task titles, instructions, conversation names, or account info.
// When showProjectNames is false, Label is anonymized ("项目 A" / "项目 B" / "项目 C" / "项目 D" / "其他").
public sealed record WeeklyReportProject(string Label,long Tokens,double SharePercent,bool IsOther=false,int OtherCount=0) {
    public string PercentageText=>Tokens>0&&SharePercent<0.1?"<0.1%":SharePercent.ToString("F1",CultureInfo.InvariantCulture)+"%";
    public string RoundedPercentageText=>Math.Round(SharePercent,0,MidpointRounding.AwayFromZero).ToString("0",CultureInfo.InvariantCulture)+"%";
}

public sealed record WeeklyComparison(long PreviousTokens,double ChangePercent) {
    public int RoundedPercent=>(int)Math.Round(ChangePercent,0,MidpointRounding.AwayFromZero);
    public string SummaryText=>RoundedPercent switch {
        >0=>$"多 {RoundedPercent}%",
        <0=>$"少 {-RoundedPercent}%",
        _=>"持平"
    };
}

public sealed record WeeklyReport(
    QuotaToolId Source,
    DateOnly StartDate,
    DateOnly EndDate,
    long TotalTokens,
    long InputTokens,
    long CachedTokens,
    long OutputTokens,
    int TaskCount,
    int ActiveDays,
    IReadOnlyList<WeeklyReportDay> Days,
    WeeklyReportDay PeakDay,
    double CachedSharePercent,
    IReadOnlyList<WeeklyReportProject> Projects,
    WeeklyComparison? Comparison,
    bool IsIncomplete,
    bool IsSparse,
    bool ProjectNamesShown) {
    public string SourceName=>Source.DisplayName();
    public (string Number,string Unit) HeroNumber=>WeeklyNumbers.Split(TotalTokens);
    public string TotalTokensText=>WeeklyNumbers.Format(TotalTokens);
    public string DateRangeText=>StartDate.Year!=EndDate.Year
        ?$"{StartDate.Year}年{StartDate.Month}月{StartDate.Day}日 – {EndDate.Year}年{EndDate.Month}月{EndDate.Day}日"
        :StartDate.Month!=EndDate.Month
            ?$"{StartDate.Month}月{StartDate.Day}日 – {EndDate.Month}月{EndDate.Day}日"
            :$"{StartDate.Month}月{StartDate.Day}日 – {EndDate.Day}日";
    public string CachedShareText=>Math.Round(CachedSharePercent,0,MidpointRounding.AwayFromZero).ToString("0",CultureInfo.InvariantCulture)+"%";
}

public sealed record WeeklyReportResult(WeeklyReportStatus Status,WeeklyReport? Report) {
    public bool HasData=>Status==WeeklyReportStatus.Ready&&Report is not null;
    public static WeeklyReportResult Empty {get;}=new(WeeklyReportStatus.NoData,null);
}

public static class WeeklyNumbers {
    public static (string Number,string Unit) Split(long value) {
        if(value<=0)return ("0","");
        if(value<10_000)return (value.ToString("N0",CultureInfo.InvariantCulture),"");
        if(value<1_000_000) {
            var wan=Math.Round(value/10_000m,1,MidpointRounding.AwayFromZero);
            return (TrimOneDecimal(wan),"万");
        }
        if(value<100_000_000) {
            var wan=Math.Round(value/10_000m,0,MidpointRounding.AwayFromZero);
            if(wan<10_000m)return (wan.ToString("0",CultureInfo.InvariantCulture),"万");
            // 99,995,000+ rounds up to 10,000 万 -> carry over into 1 亿.
            return ("1","亿");
        }
        var yi=value/100_000_000m;
        if(yi<100m) {
            var rounded=Math.Round(yi,1,MidpointRounding.AwayFromZero);
            return (TrimOneDecimal(rounded),"亿");
        }
        return (Math.Round(yi,0,MidpointRounding.AwayFromZero).ToString("0",CultureInfo.InvariantCulture),"亿");
    }

    public static string Format(long value) {
        var (number,unit)=Split(value);
        return unit.Length==0?number:$"{number} {unit}";
    }

    static string TrimOneDecimal(decimal value) {
        var whole=decimal.Truncate(value);
        return value==whole?whole.ToString("0",CultureInfo.InvariantCulture):value.ToString("0.0",CultureInfo.InvariantCulture);
    }
}

public static class WeeklyReportBuilder {
    static readonly string[] AnonymousLabels=["项目 A","项目 B","项目 C","项目 D"];
    static readonly string[] WeekdayLabels=["日","一","二","三","四","五","六"];

    public static WeeklyReportResult Build(
        IndexResult index,
        bool showProjectNames=false,
        DateTimeOffset? now=null,
        TimeZoneInfo? timeZone=null,
        QuotaToolId source=QuotaToolId.Codex)=>
        Build(index.Tasks,showProjectNames,now,timeZone,source,index.Unreadable,index.Skipped);

    public static WeeklyReportResult Build(
        IEnumerable<SettledTask> tasks,
        bool showProjectNames=false,
        DateTimeOffset? now=null,
        TimeZoneInfo? timeZone=null,
        QuotaToolId source=QuotaToolId.Codex,
        int unreadableFiles=0,
        int skippedRecords=0) {
        var tz=timeZone??TimeZoneInfo.Local;
        var reference=now??DateTimeOffset.Now;
        var localNow=TimeZoneInfo.ConvertTime(reference,tz);
        var endDate=DateOnly.FromDateTime(localNow.DateTime);
        var startDate=endDate.AddDays(-6);
        var prevEndDate=startDate.AddDays(-1);
        var prevStartDate=startDate.AddDays(-7);

        var deduped=UsageIndex.Deduplicate(tasks);
        var valid=new List<(SettledTask Task,DateOnly Date)>();
        DateTimeOffset? earliest=null;
        foreach(var task in deduped) {
            if(task.Completed>reference)continue;
            if(earliest is null||task.Completed<earliest.Value)earliest=task.Completed;
            var localDate=DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(task.Completed,tz).DateTime);
            valid.Add((task,localDate));
        }

        var currentTasks=valid.Where(x=>x.Date>=startDate&&x.Date<=endDate).ToList();
        var totalTokens=currentTasks.Sum(x=>x.Task.Tokens.Total);
        if(totalTokens<=0)return WeeklyReportResult.Empty;

        long inputTokens=0,cachedTokens=0,outputTokens=0;
        var dayTotals=new long[7];
        var partialInWindow=false;
        foreach(var (task,date) in currentTasks) {
            inputTokens+=task.Tokens.Input;
            cachedTokens+=Math.Min(task.Tokens.Input,task.Tokens.Cached);
            outputTokens+=task.Tokens.Output;
            partialInWindow|=task.Partial;
            var index=date.DayNumber-startDate.DayNumber;
            if((uint)index<7)dayTotals[index]+=task.Tokens.Total;
        }
        cachedTokens=Math.Min(inputTokens,cachedTokens);

        var peakIndex=0;
        for(var i=1;i<7;i++)if(dayTotals[i]>dayTotals[peakIndex])peakIndex=i;
        var days=new WeeklyReportDay[7];
        var activeDays=0;
        for(var i=0;i<7;i++) {
            var date=startDate.AddDays(i);
            if(dayTotals[i]>0)activeDays++;
            days[i]=new(date,WeekdayLabels[(int)date.DayOfWeek],dayTotals[i],i==peakIndex);
        }

        // Group by full directory path so identically named folders under different roots remain distinct.
        var grouped=currentTasks
            .Where(x=>x.Task.Tokens.Total>0)
            .GroupBy(x=>x.Task.Project,StringComparer.Ordinal)
            .Select(g=>(Path:g.Key,Total:g.Sum(x=>x.Task.Tokens.Total)))
            .OrderByDescending(x=>x.Total)
            .ThenBy(x=>x.Path,StringComparer.Ordinal)
            .ToList();

        var projectList=new List<WeeklyReportProject>();
        if(grouped.Count<=4) {
            for(var i=0;i<grouped.Count;i++) {
                var label=showProjectNames?UsageSummary.ProjectName(grouped[i].Path):AnonymousLabels[i];
                projectList.Add(new(label,grouped[i].Total,UsageSummary.Share(grouped[i].Total,totalTokens)));
            }
        }else {
            for(var i=0;i<3;i++) {
                var label=showProjectNames?UsageSummary.ProjectName(grouped[i].Path):AnonymousLabels[i];
                projectList.Add(new(label,grouped[i].Total,UsageSummary.Share(grouped[i].Total,totalTokens)));
            }
            var otherTotal=grouped.Skip(3).Sum(x=>x.Total);
            projectList.Add(new("其他",otherTotal,UsageSummary.Share(otherTotal,totalTokens),IsOther:true,OtherCount:grouped.Count-3));
        }

        WeeklyComparison? comparison=null;
        var prevWeekStart=StartOfDay(prevStartDate,tz);
        if(earliest is {} first&&first<=prevWeekStart) {
            var previousTotal=valid.Where(x=>x.Date>=prevStartDate&&x.Date<=prevEndDate).Sum(x=>x.Task.Tokens.Total);
            if(previousTotal>0) {
                var change=(totalTokens-previousTotal)/(double)previousTotal*100.0;
                comparison=new(previousTotal,change);
            }
        }

        var cachedShare=Math.Clamp(UsageSummary.Share(cachedTokens,totalTokens),0,100);
        var taskCount=currentTasks.Count;
        var report=new WeeklyReport(
            Source:source,
            StartDate:startDate,
            EndDate:endDate,
            TotalTokens:totalTokens,
            InputTokens:inputTokens,
            CachedTokens:cachedTokens,
            OutputTokens:outputTokens,
            TaskCount:taskCount,
            ActiveDays:activeDays,
            Days:Array.AsReadOnly(days),
            PeakDay:days[peakIndex],
            CachedSharePercent:cachedShare,
            Projects:projectList.AsReadOnly(),
            Comparison:comparison,
            IsIncomplete:partialInWindow||unreadableFiles>0||skippedRecords>0,
            IsSparse:taskCount<3||activeDays<=1,
            ProjectNamesShown:showProjectNames);
        return new(WeeklyReportStatus.Ready,report);
    }

    static DateTimeOffset StartOfDay(DateOnly date,TimeZoneInfo tz) {
        var local=date.ToDateTime(TimeOnly.MinValue);
        if(tz.IsInvalidTime(local)) {
            for(var m=1;m<=180;m++) {
                var candidate=local.AddMinutes(m);
                if(!tz.IsInvalidTime(candidate)){local=candidate;break;}
            }
        }
        var offset=tz.IsAmbiguousTime(local)?tz.GetAmbiguousTimeOffsets(local).Max():tz.GetUtcOffset(local);
        return new(local,offset);
    }
}
