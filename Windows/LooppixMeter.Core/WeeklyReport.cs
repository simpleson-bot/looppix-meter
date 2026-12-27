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
    IReadOnlyList<QuotaToolId> Sources,
    DateOnly StartDate,
    DateOnly EndDate,
    long TotalTokens,
    long InputTokens,
    long CachedTokens,
    long OutputTokens,
    int? TaskCount,
    int ActiveDays,
    IReadOnlyList<WeeklyReportDay> Days,
    WeeklyReportDay PeakDay,
    double CachedSharePercent,
    IReadOnlyList<WeeklyReportProject> Projects,
    WeeklyComparison? Comparison,
    bool IsIncomplete,
    bool IsSparse,
    bool ProjectNamesShown) {
    // Always Claude first, as everywhere else.
    public QuotaToolId Source=>Sources[0];
    public string SourceName=>string.Join(" 和 ",Sources.Select(x=>x.DisplayName()));
    // Whose records on this computer were counted. For Claude that is Claude Code only, not the web site or the app.
    public string RecordsName=>string.Join(" 和 ",Sources.Select(x=>x==QuotaToolId.Claude?"Claude Code":x.DisplayName()));
    // Only Codex records have tasks that could be incomplete.
    public string IncompleteText=>(Sources is [QuotaToolId.Codex]?"部分任务记录不完整":"部分记录不完整")+"，只统计了已知用量";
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
        var week=new Week(now,timeZone);
        return Build([Records(tasks,week,source,unreadableFiles>0||skippedRecords>0)],week,showProjectNames);
    }

    // The chosen tools together; null leaves a tool out. Claude Code keeps no tasks, so with it the report has no task count.
    public static WeeklyReportResult Build(
        ClaudeUsageResult? claude,
        IndexResult? codex,
        bool showProjectNames=false,
        DateTimeOffset? now=null,
        TimeZoneInfo? timeZone=null) {
        var week=new Week(now,timeZone);
        var sources=new List<Source>();
        if(claude is not null)sources.Add(Records(claude,week));
        if(codex is not null)sources.Add(Records(codex.Tasks,week,QuotaToolId.Codex,codex.Unreadable>0||codex.Skipped>0));
        return Build(sources,week,showProjectNames);
    }

    // What one tool used in one project on one day, whatever its records look like.
    readonly record struct Row(DateOnly Date,string Project,long Input,long Cached,long Output) {
        public long Total=>Input+Output;
    }
    // WholePrevious: the records reach back to the start of the previous week, so that week is not just a part of itself.
    sealed record Source(QuotaToolId Tool,List<Row> Rows,int? Tasks,bool WholePrevious,bool Incomplete);
    sealed class Week {
        public readonly DateTimeOffset Now;
        public readonly TimeZoneInfo Zone;
        public readonly DateOnly Start,End;
        public DateOnly PreviousStart=>Start.AddDays(-7);
        public Week(DateTimeOffset? now,TimeZoneInfo? zone) {
            Zone=zone??TimeZoneInfo.Local;Now=now??DateTimeOffset.Now;
            End=DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(Now,Zone).DateTime);Start=End.AddDays(-6);
        }
        public bool Has(DateOnly date)=>date>=Start&&date<=End;
        public bool PreviousHas(DateOnly date)=>date>=PreviousStart&&date<Start;
    }

    static Source Records(IEnumerable<SettledTask> tasks,Week week,QuotaToolId tool,bool unread) {
        var rows=new List<Row>();
        DateTimeOffset? earliest=null;
        var count=0;
        var partial=false;
        var previousIncomplete=unread;
        foreach(var task in UsageIndex.Deduplicate(tasks)) {
            if(task.Completed>week.Now)continue;
            if(earliest is null||task.Completed<earliest.Value)earliest=task.Completed;
            var date=DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(task.Completed,week.Zone).DateTime);
            rows.Add(new(date,task.Project,task.Tokens.Input,Math.Min(task.Tokens.Input,task.Tokens.Cached),task.Tokens.Output));
            if(week.PreviousHas(date))previousIncomplete|=task.Partial;
            if(!week.Has(date))continue;
            count++;
            partial|=task.Partial;
        }
        return new(tool,rows,count,!previousIncomplete&&earliest<=StartOfDay(week.PreviousStart,week.Zone),partial||unread);
    }
    // Claude rows carry local dates only: a record on the first day itself does not prove that the day is whole.
    static Source Records(ClaudeUsageResult claude,Week week)=>new(QuotaToolId.Claude,
        claude.Rows.Select(x=>new Row(x.Day,x.Project,x.Tokens.Input,x.Tokens.CacheRead,x.Tokens.Output)).ToList(),
        null,!claude.Incomplete&&claude.Rows.Any(x=>x.Day<week.PreviousStart),claude.Incomplete);

    // Codex alone keeps telling paths apart exactly, as its other lists do. Otherwise two spellings of one Windows folder are one project.
    static string Folder(string path)=>(path.StartsWith(@"\\?\")?path[4..]:path).Replace('/','\\').TrimEnd('\\').ToUpperInvariant();

    static WeeklyReportResult Build(List<Source> sources,Week week,bool showProjectNames) {
        var startDate=week.Start;
        var current=sources.SelectMany(x=>x.Rows).Where(x=>week.Has(x.Date)).ToList();
        var totalTokens=current.Sum(x=>x.Total);
        if(totalTokens<=0)return WeeklyReportResult.Empty;

        long inputTokens=0,cachedTokens=0,outputTokens=0;
        var dayTotals=new long[7];
        foreach(var row in current) {
            inputTokens+=row.Input;
            cachedTokens+=row.Cached;
            outputTokens+=row.Output;
            dayTotals[row.Date.DayNumber-startDate.DayNumber]+=row.Total;
        }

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
        // One folder in several spellings is named by the most used one.
        var exact=sources.All(x=>x.Tool==QuotaToolId.Codex);
        var grouped=current
            .Where(x=>x.Total>0)
            .GroupBy(x=>x.Project,StringComparer.Ordinal)
            .Select(g=>(Path:g.Key,Total:g.Sum(x=>x.Total)))
            .OrderByDescending(x=>x.Total)
            .ThenBy(x=>x.Path,StringComparer.Ordinal)
            .GroupBy(x=>exact?x.Path:Folder(x.Path),StringComparer.Ordinal)
            .Select(g=>(g.First().Path,Total:g.Sum(x=>x.Total)))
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
        if(sources.All(x=>x.WholePrevious)) {
            var previousTotal=sources.SelectMany(x=>x.Rows).Where(x=>week.PreviousHas(x.Date)).Sum(x=>x.Total);
            if(previousTotal>0) {
                var change=(totalTokens-previousTotal)/(double)previousTotal*100.0;
                comparison=new(previousTotal,change);
            }
        }

        var cachedShare=Math.Clamp(UsageSummary.Share(cachedTokens,totalTokens),0,100);
        int? taskCount=sources.Any(x=>x.Tasks is null)?null:sources.Sum(x=>x.Tasks);
        var report=new WeeklyReport(
            Sources:sources.Select(x=>x.Tool).ToArray(),
            StartDate:startDate,
            EndDate:week.End,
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
            IsIncomplete:sources.Any(x=>x.Incomplete),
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
