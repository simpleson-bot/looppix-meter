using System.Text.Json;
using LooppixMeter.Core;

static class WeeklyReportChecks {
    public static void Run(Action<bool,string> check) {
        using var fixtureDoc=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"weekly-report-cases.json")));
        var root=fixtureDoc.RootElement;

        // 1. Chinese number formatting & carry-over boundaries from shared fixture.
        foreach(var item in root.GetProperty("numberFormats").EnumerateArray()) {
            var value=item.GetProperty("value").GetInt64();
            var expectedText=item.GetProperty("text").GetString()!;
            var expectedNumber=item.GetProperty("number").GetString()!;
            var expectedUnit=item.GetProperty("unit").GetString()!;
            var (num,unit)=WeeklyNumbers.Split(value);
            check(WeeklyNumbers.Format(value)==expectedText&&num==expectedNumber&&unit==expectedUnit,$"weekly number {value} -> {expectedText}");
        }
        check(WeeklyNumbers.Format(-5)=="0"&&WeeklyNumbers.Split(-5)==("0",""),"weekly negative number clamps to 0");

        // 2. Shared fixture report scenarios.
        foreach(var item in root.GetProperty("cases").EnumerateArray()) {
            var name=item.GetProperty("name").GetString()!;
            var now=DateTimeOffset.Parse(item.GetProperty("now").GetString()!);
            var offsetMinutes=item.GetProperty("utcOffsetMinutes").GetInt32();
            var tz=TimeZoneInfo.CreateCustomTimeZone("fixed-"+offsetMinutes,TimeSpan.FromMinutes(offsetMinutes),"Fixed","Fixed");
            var showNames=item.GetProperty("showProjectNames").GetBoolean();
            var tasks=item.GetProperty("tasks").EnumerateArray().Select(t=>{
                var completed=DateTimeOffset.Parse(t.GetProperty("completed").GetString()!);
                var partial=t.TryGetProperty("partial",out var p)&&p.GetBoolean();
                return new SettledTask(
                    Id:t.GetProperty("id").GetString()!,
                    Conversation:"conv-secret-"+t.GetProperty("id").GetString(),
                    Project:t.GetProperty("project").GetString()!,
                    Started:completed.AddMinutes(-5),
                    Completed:completed,
                    Tokens:new(t.GetProperty("input").GetInt64(),t.GetProperty("cached").GetInt64(),t.GetProperty("output").GetInt64()),
                    Partial:partial,
                    Instruction:Instruction.From("机密需求：给大客户改合同报价"));
            }).ToList();

            var result=WeeklyReportBuilder.Build(tasks,showNames,now,tz);
            var expected=item.GetProperty("expected");
            var expectedStatus=expected.GetProperty("status").GetString()!;
            if(expectedStatus=="noData") {
                check(!result.HasData&&result.Status==WeeklyReportStatus.NoData&&result.Report is null,"weekly fixture noData "+name);
                continue;
            }
            check(result.HasData&&result.Report is not null,"weekly fixture ready "+name);
            var r=result.Report!;
            check(r.StartDate==DateOnly.Parse(expected.GetProperty("startDate").GetString()!)&&r.EndDate==DateOnly.Parse(expected.GetProperty("endDate").GetString()!),"weekly fixture dates "+name);
            check(r.DateRangeText==expected.GetProperty("dateRangeText").GetString(),"weekly fixture date range text "+name);
            check(r.TotalTokens==expected.GetProperty("totalTokens").GetInt64(),"weekly fixture total "+name);
            check(r.TaskCount==expected.GetProperty("taskCount").GetInt32(),"weekly fixture task count "+name);
            check(r.ActiveDays==expected.GetProperty("activeDays").GetInt32(),"weekly fixture active days "+name);
            var expectedDaily=expected.GetProperty("dailyTokens").EnumerateArray().Select(x=>x.GetInt64()).ToArray();
            check(r.Days.Select(d=>d.Tokens).SequenceEqual(expectedDaily),"weekly fixture daily "+name);
            check(r.PeakDay.Date==DateOnly.Parse(expected.GetProperty("peakDate").GetString()!)&&r.Days.Count(d=>d.IsPeak)==1,"weekly fixture peak "+name);
            check((int)Math.Round(r.CachedSharePercent,0,MidpointRounding.AwayFromZero)==expected.GetProperty("cachedShareRounded").GetInt32(),"weekly fixture cached share "+name);
            var expectedLabels=expected.GetProperty("projectLabels").EnumerateArray().Select(x=>x.GetString()!).ToArray();
            check(r.Projects.Select(p=>p.Label).SequenceEqual(expectedLabels),"weekly fixture project labels "+name);
            check((r.Projects.FirstOrDefault(p=>p.IsOther)?.OtherCount??0)==expected.GetProperty("otherCount").GetInt32(),"weekly fixture other count "+name);
            var expectedComp=expected.GetProperty("comparisonSummary").ValueKind==JsonValueKind.Null?null:expected.GetProperty("comparisonSummary").GetString();
            check(r.Comparison?.SummaryText==expectedComp,"weekly fixture comparison "+name);
            check(r.IsIncomplete==expected.GetProperty("isIncomplete").GetBoolean(),"weekly fixture incomplete "+name);
            check(r.IsSparse==expected.GetProperty("isSparse").GetBoolean(),"weekly fixture sparse "+name);
            check(r.Source==QuotaToolId.Codex&&r.SourceName=="Codex","weekly fixture source "+name);
        }

        // 3. Privacy check: default report contains zero project names, paths, instructions, titles, or account strings.
        {
            var tz=TimeZoneInfo.CreateCustomTimeZone("utc8",TimeSpan.FromHours(8),"UTC+8","UTC+8");
            var now=new DateTimeOffset(2026,12,27,18,0,0,TimeSpan.FromHours(8));
            var tasks=new[]{
                new SettledTask("id1","conv-top-secret",@"C:\Users\Alice\Clients\SuperSecretClient",now.AddDays(-2),now.AddDays(-2).AddMinutes(10),new(900_000,500_000,100_000),Instruction:Instruction.From("帮大客户重写核心支付协议")),
                new SettledTask("id2","conv-second",@"D:\Private\ConfidentialApp",now.AddDays(-1),now.AddDays(-1).AddMinutes(10),new(450_000,200_000,50_000),Instruction:Instruction.From("修复内部财务报表")),
                new SettledTask("id3","conv-third",@"E:\Vault\HiddenRepo",now.AddHours(-2),now.AddHours(-1),new(180_000,90_000,20_000),Instruction:Instruction.From("核对账号 alice@example.com"))
            };
            var anon=WeeklyReportBuilder.Build(tasks,showProjectNames:false,now:now,timeZone:tz);
            var anonJson=JsonSerializer.Serialize(anon);
            foreach(var forbidden in new[]{"SuperSecretClient","ConfidentialApp","HiddenRepo","Users","Alice","Clients","conv-top-secret","大客户","支付协议","财务报表","alice@example.com"})
                check(!anonJson.Contains(forbidden,StringComparison.OrdinalIgnoreCase),"weekly anonymized report hides "+forbidden);

            var named=WeeklyReportBuilder.Build(tasks,showProjectNames:true,now:now,timeZone:tz);
            var namedJson=JsonSerializer.Serialize(named);
            check(named.Report!.Projects.Select(p=>p.Label).SequenceEqual(["SuperSecretClient","ConfidentialApp","HiddenRepo"]),"weekly named report shows leaf names only");
            foreach(var forbidden in new[]{@"C:\Users","Alice","Clients","Private","Vault","conv-top-secret","支付协议","alice@example.com"})
                check(!namedJson.Contains(forbidden,StringComparison.OrdinalIgnoreCase),"weekly named report still hides "+forbidden);
        }

        // 4. Consistency with UsageSummary.Filter(..., 7, now) on local timezone.
        {
            var localNow=DateTimeOffset.Now;
            var localMidnight=new DateTimeOffset(localNow.LocalDateTime.Date.AddDays(-6));
            var tasks=new[]{
                new SettledTask("before","c","P1",localMidnight.AddMinutes(-2),localMidnight.AddSeconds(-1),new(900,0,100)),
                new SettledTask("edge-in","c","P1",localMidnight,localMidnight,new(1800,600,200)),
                new SettledTask("mid","c","P2",localNow.AddDays(-2),localNow.AddDays(-2),new(2700,900,300)),
                new SettledTask("now-in","c","P2",localNow.AddMinutes(-1),localNow,new(900,300,100)),
                new SettledTask("future","c","P3",localNow.AddMinutes(1),localNow.AddSeconds(1),new(5000,0,5000))
            };
            var expected=UsageSummary.Filter(tasks,7,localNow);
            var report=WeeklyReportBuilder.Build(tasks,now:localNow,timeZone:TimeZoneInfo.Local).Report!;
            check(report.TotalTokens==expected.Sum(x=>x.Tokens.Total)&&report.TaskCount==expected.Count,"weekly window matches UsageSummary.Filter(...,7,now)");
        }

        // 5. DST handling: 23-hour spring-forward day, 25-hour fall-back day, and midnight spring-forward gap.
        {
            var ny=FindZone("America/New_York","Eastern Standard Time");
            if(ny is not null) {
                // Spring forward: 2026-03-08 02:00 -> 03:00 (23-hour day).
                var springNow=new DateTimeOffset(2026,3,10,12,0,0,TimeSpan.FromHours(-4));
                var springTasks=new[]{
                    new SettledTask("s1","c","P",new(2026,3,8,1,30,0,TimeSpan.FromHours(-5)),new(2026,3,8,1,30,0,TimeSpan.FromHours(-5)),new(9000,3000,1000)),
                    new SettledTask("s2","c","P",new(2026,3,8,3,30,0,TimeSpan.FromHours(-4)),new(2026,3,8,3,30,0,TimeSpan.FromHours(-4)),new(18000,6000,2000)),
                    new SettledTask("s3","c","P",new(2026,3,9,10,0,0,TimeSpan.FromHours(-4)),new(2026,3,9,10,0,0,TimeSpan.FromHours(-4)),new(9000,0,1000))
                };
                var springReport=WeeklyReportBuilder.Build(springTasks,now:springNow,timeZone:ny).Report!;
                check(springReport.Days.Count==7&&springReport.Days.Single(d=>d.Date==new DateOnly(2026,3,8)).Tokens==30_000&&springReport.ActiveDays==2,"weekly DST spring-forward groups same local day");

                // Fall back: 2026-11-01 01:30 occurs twice (-04:00 and -05:00) (25-hour day).
                var fallNow=new DateTimeOffset(2026,11,3,12,0,0,TimeSpan.FromHours(-5));
                var fallTasks=new[]{
                    new SettledTask("f1","c","P",new(2026,11,1,1,30,0,TimeSpan.FromHours(-4)),new(2026,11,1,1,30,0,TimeSpan.FromHours(-4)),new(10000,0,2000)),
                    new SettledTask("f2","c","P",new(2026,11,1,1,30,0,TimeSpan.FromHours(-5)),new(2026,11,1,1,30,0,TimeSpan.FromHours(-5)),new(20000,0,3000)),
                    new SettledTask("f3","c","P",new(2026,11,2,9,0,0,TimeSpan.FromHours(-5)),new(2026,11,2,9,0,0,TimeSpan.FromHours(-5)),new(4000,0,1000))
                };
                var fallReport=WeeklyReportBuilder.Build(fallTasks,now:fallNow,timeZone:ny).Report!;
                check(fallReport.Days.Single(d=>d.Date==new DateOnly(2026,11,1)).Tokens==35_000&&fallReport.TotalTokens==40_000,"weekly DST fall-back combines repeated hour");
            }

            // Custom zone with DST spring-forward right at midnight (00:00 -> 01:00) to verify StartOfDay does not throw.
            var rule=TimeZoneInfo.AdjustmentRule.CreateAdjustmentRule(
                new DateTime(2026,1,1),new DateTime(2026,12,31),TimeSpan.FromHours(1),
                TimeZoneInfo.TransitionTime.CreateFixedDateRule(new DateTime(1,1,1,0,0,0),3,1),
                TimeZoneInfo.TransitionTime.CreateFixedDateRule(new DateTime(1,1,1,0,0,0),10,1));
            var midnightDst=TimeZoneInfo.CreateCustomTimeZone("midnight-dst",TimeSpan.FromHours(-3),"MDST","MDST","MDST",[rule]);
            var mdNow=new DateTimeOffset(2026,3,14,12,0,0,TimeSpan.FromHours(-2)); // prevStartDate = 2026-03-01 (midnight invalid!)
            var mdTasks=new[]{
                new SettledTask("m0","c","P",new(2026,2,28,23,0,0,TimeSpan.FromHours(-3)),new(2026,2,28,23,0,0,TimeSpan.FromHours(-3)),new(1000,0,0)),
                new SettledTask("m1","c","P",new(2026,3,2,10,0,0,TimeSpan.FromHours(-2)),new(2026,3,2,10,0,0,TimeSpan.FromHours(-2)),new(10000,0,0)),
                new SettledTask("m2","c","P",new(2026,3,12,10,0,0,TimeSpan.FromHours(-2)),new(2026,3,12,10,0,0,TimeSpan.FromHours(-2)),new(15000,0,0))
            };
            var mdReport=WeeklyReportBuilder.Build(mdTasks,now:mdNow,timeZone:midnightDst).Report!;
            check(mdReport.Comparison is {SummaryText:"多 50%"},"weekly DST midnight gap handles prevStartDate safely");
        }

        // 6. Week-over-week edge cases: previous week 0, negative change, flat, exact boundary, sparse (3 tasks in 1 day vs 2 tasks in 2 days), 4 projects (no "其他"), IndexResult overload, future Claude source.
        {
            var tz=TimeZoneInfo.CreateCustomTimeZone("utc8",TimeSpan.FromHours(8),"UTC+8","UTC+8");
            var now=new DateTimeOffset(2026,1,3,18,0,0,TimeSpan.FromHours(8));
            // Cross-year date range: 2025-12-28 .. 2026-01-03.
            var zeroPrev=new[]{
                new SettledTask("old","c","P1",now.AddDays(-20),now.AddDays(-20),new(10000,0,0)),
                new SettledTask("c1","c","P1",now.AddDays(-1),now.AddDays(-1),new(10000,0,0)),
                new SettledTask("c2","c","P2",now,now,new(10000,0,0))
            };
            var rZeroPrev=WeeklyReportBuilder.Build(zeroPrev,now:now,timeZone:tz).Report!;
            check(rZeroPrev.Comparison is null&&rZeroPrev.DateRangeText=="2025年12月28日 – 2026年1月3日"&&rZeroPrev.IsSparse,"weekly zero prev week returns null comparison without divide-by-zero; 2 tasks across 2 days is sparse");

            // 3 tasks all on 1 day -> still sparse (ActiveDays == 1).
            var oneDayThreeTasks=new[]{
                new SettledTask("d1","c","P1",now.AddHours(-3),now.AddHours(-3),new(10000,0,0)),
                new SettledTask("d2","c","P2",now.AddHours(-2),now.AddHours(-2),new(10000,0,0)),
                new SettledTask("d3","c","P3",now.AddHours(-1),now.AddHours(-1),new(10000,0,0)),
                new SettledTask("d4","c","P4",now,now,new(10000,0,0))
            };
            var rFourProjects=WeeklyReportBuilder.Build(oneDayThreeTasks,now:now,timeZone:tz).Report!;
            check(rFourProjects.IsSparse&&rFourProjects.Projects.Select(p=>p.Label).SequenceEqual(["项目 A","项目 B","项目 C","项目 D"])&&rFourProjects.Projects.All(p=>!p.IsOther),"weekly 4 projects use A-D without 其他 and 1 active day is sparse");

            // Decrease and flat comparison.
            var prevStartExact=new DateTimeOffset(2025,12,21,0,0,0,TimeSpan.FromHours(8));
            var decrease=new[]{
                new SettledTask("p1","c","P1",prevStartExact,prevStartExact,new(100_000,0,0)),
                new SettledTask("c1","c","P1",now.AddDays(-2),now.AddDays(-2),new(50_000,0,0)),
                new SettledTask("c2","c","P1",now.AddDays(-1),now.AddDays(-1),new(20_000,0,0)),
                new SettledTask("c3","c","P1",now,now,new(10_000,0,0))
            };
            var rDec=WeeklyReportBuilder.Build(decrease,now:now,timeZone:tz).Report!;
            check(rDec.Comparison is {SummaryText:"少 20%"}&&!rDec.IsSparse,"weekly exact prevStart boundary qualifies and reports decrease");

            var flat=new[]{
                new SettledTask("p1","c","P1",prevStartExact,prevStartExact,new(100_000,0,0)),
                new SettledTask("c1","c","P1",now,now,new(100_000,0,0))
            };
            check(WeeklyReportBuilder.Build(flat,now:now,timeZone:tz).Report!.Comparison is {SummaryText:"持平"},"weekly equal totals report 持平");

            // IndexResult overload propagates unreadable/skipped into IsIncomplete, and source supports future tool IDs.
            var index=new IndexResult([new("x","c","P1",now,now,new(10000,5000,2000))],1,0,Skipped:1,Unreadable:0,BytesRead:0);
            var fromIndex=WeeklyReportBuilder.Build(index,now:now,timeZone:tz,source:QuotaToolId.Claude).Report!;
            check(fromIndex.IsIncomplete&&fromIndex.Source==QuotaToolId.Claude&&fromIndex.SourceName=="Claude","weekly IndexResult propagates incomplete and supports future tool id");
        }
    }

    static TimeZoneInfo? FindZone(params string[] ids) {
        foreach(var id in ids)try{return TimeZoneInfo.FindSystemTimeZoneById(id);}catch(TimeZoneNotFoundException){}catch(InvalidTimeZoneException){}
        return null;
    }
}
