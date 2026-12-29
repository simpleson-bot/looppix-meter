"""Windows x64 only: build disposable NSIS products and exercise the real handoff."""
import hashlib, os, subprocess, sys, tempfile, time, uuid, winreg
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from package import ROOT, NSIS, inventory, extraction_script

product='MeterTest'+uuid.uuid4().hex[:12]
base='Software\\'+product
uninstall='Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\'+product
scripts=ROOT/'Windows/Scripts'
env=os.environ.copy()
env.pop('METER_UPDATE_SESSION',None)

def run(*args):
    try:
        subprocess.run(args,check=True,timeout=90,env=env)
    except subprocess.CalledProcessError:
        if 'TEST_ROOT' in env and (error:=Path(env['TEST_ROOT'])/'error').is_file():
            print(error.read_text('utf8'),flush=True)
        raise

def package(root,build):
    folder=root/f'payload{build}'
    run('dotnet','publish',root/'test.csproj','-c','Release','-o',folder,
        f'-p:Version=1.0.{build}',f'-p:FileVersion=1.0.{build}.{build}')
    (folder/'zz-last.txt').write_text(str(build))
    (folder/('case.txt' if build==1 else 'CASE.txt')).write_text(str(build))
    if build!=2:(folder/'removed.txt').write_text(str(build))
    if build==1:(folder/'edited.txt').write_text('original')
    (folder/(product+'.Core.dll')).write_text(str(build))
    if build==2:
        (folder/'zz-sub').mkdir()
        (folder/'zz-sub/new.txt').write_text('added')
        (folder/'zz-new.txt').write_text('added')
    inventory(folder)
    setup=root/f'setup{build}.exe'
    script=(scripts/'installer.nsi').read_text('utf8')
    script=script.replace('LooppixMeter',product).replace('Looppix Meter',product)
    script=script.replace(r'Software\Looppix\Meter',base).replace(
        r'Software\Microsoft\Windows\CurrentVersion\Run',base+'\\Run')
    script=script.replace('$SMPROGRAMS',str(root/'shortcuts')).replace('$LOCALAPPDATA',str(root/'data'))
    script=script.replace(r'..\Assets',str(ROOT/'Windows/Assets')).replace(r'..\Docs',str(ROOT/'Windows/Docs'))
    script=script.replace(r'..\README.md',str(ROOT/'Windows/README.md'))
    script=script.replace(r'..\README.zh-Hant.md',str(ROOT/'Windows/README.zh-Hant.md'))
    script=script.replace(r'..\README.en.md',str(ROOT/'Windows/README.en.md'))
    script=script.replace(r'..\..\LICENSE',str(ROOT/'LICENSE'))
    script=script.replace(r'..\..\TRADEMARKS.md',str(ROOT/'TRADEMARKS.md'))
    script='\n'.join(f'OutFile "{setup}"' if line.startswith('OutFile ') else line for line in script.splitlines())
    for forbidden in ('LooppixMeter','Looppix Meter',r'Software\Looppix',r'CurrentVersion\Run','$SMPROGRAMS','$LOCALAPPDATA'):
        if forbidden in script:raise RuntimeError('Isolation check failed')
    script=script.replace("      Goto extract",f"""
      ReadEnvStr $1 "TEST_MODE"
      StrCmp $1 "extract" 0 +4
      FileOpen $2 "{root/'extracting'}" w
      FileClose $2
      Sleep 200
      ClearErrors
      Goto extract""")
    (root/'test.nsi').write_text(script,'utf8')
    (root/'uninstall-files-x64.nsh').write_text('; Test only\n')
    extract=extraction_script(folder,root/"extract.nsh")
    run(*[x for x in NSIS if not x.startswith(('/DVERSION','/DBUILD'))],'/WX','/V2',
        '/DARCH=x64',f'/DEXTRACT={extract}',f'/DVERSION=1.0.{build}',f'/DBUILD={build}',f'/DPAYLOAD={folder}',root/'test.nsi')
    return setup

def exercise(root,lane):
    # Instrument only this disposable assembly. Kill this helper itself after
    # successful transactional renames, before the commit or during rollback.
    source=(ROOT/'Windows/LooppixMeter.Desktop/UpdateInstaller.cs').read_text('utf8')
    assert 'RunOnce' not in source
    hook='if(!MoveFileTransactedW(from,to,0,0,0,tx))throw new Win32Exception();'
    assert source.count(hook)==1
    source=source.replace(hook,hook+'''
        string? mode=Environment.GetEnvironmentVariable("TEST_MODE");
        if((mode=="mixed"&&to.EndsWith("zz-last.txt"))||
           (mode=="missing"&&from.EndsWith(Program.ProductId+".exe"))||
           (mode=="index"&&from.EndsWith("meter-files.json"))||
           (mode=="reverse"&&to.EndsWith(Program.ProductId+".exe")&&from.EndsWith(".bak"))){
            File.WriteAllText(Path.Combine(Environment.GetEnvironmentVariable("TEST_ROOT")!,"killed"),mode!);
            Process.GetCurrentProcess().Kill();
        }''')
    source=source.replace('files.Prepare(CheckAbort);','''
            if(Environment.GetEnvironmentVariable("TEST_MODE") is "cancel" or "orphan"){
                for(int i=0;i<500;i++){CheckAbort();Thread.Sleep(10);}
            }
            files.Prepare(CheckAbort);
            if(Environment.GetEnvironmentVariable("TEST_MODE")=="tamper")
                File.AppendAllText(Directory.GetFiles(Directory.GetDirectories(root,".meter-*").Single(),"*.new")[0],"changed");''')
    source=source.replace('            token.ThrowIfCancellationRequested();\n            commit.Set();',"""
            if(Environment.GetEnvironmentVariable("TEST_MODE")=="before")Program.Race.Cancel();
            token.ThrowIfCancellationRequested();
            commit.Set();
            if(Environment.GetEnvironmentVariable("TEST_MODE")=="after")Program.Race.Cancel();""")
    (root/'UpdateInstaller.cs').write_text(source,'utf8')
    env.update(TEST_ROOT=str(root),TEMP=str(root),TMP=str(root))
    (root/'test.csproj').write_text(f'''<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup>
    <TargetFramework>net10.0-windows</TargetFramework><OutputType>WinExe</OutputType>
    <AssemblyName>{product}</AssemblyName><ImplicitUsings>enable</ImplicitUsings><Nullable>enable</Nullable>
    </PropertyGroup></Project>''','utf8')
    (root/'Program.cs').write_text(r'''
namespace LooppixMeter.Core {
    static class I18n { internal static string T(string key)=>key; }
    sealed class UpdateError:Exception {
        public Func<string> Provider {get;}
        public UpdateError(string msg):base(msg){Provider=()=>msg;}
        public UpdateError(Func<string> provider):base(provider()){Provider=provider;}
    }
    static class MeterVersion {
        static Version Number=>typeof(MeterVersion).Assembly.GetName().Version!;
        internal static string Name=>Number.ToString(3);
        internal static int Build=>Number.Build;
    }
}
namespace LooppixMeter.Desktop {
    static class Program {
        internal static readonly CancellationTokenSource Race=new();
        internal const string ProductId="TEST_ID";
        static async Task<int> Main(string[] args){
            var home=Environment.GetEnvironmentVariable("TEST_ROOT")!;
            if(args is ["--apply-update"]){
                int code=UpdateInstaller.Apply();
                File.WriteAllText(Path.Combine(home,"result"),code.ToString());
                return code;
            }
            using var mutex=new Mutex(true,@"Local\"+ProductId+"-"+Environment.UserName,out var first);
            if(!first)return 3;
            if(args is ["--updated"] or ["--update-failed"]){
                if(args[0]=="--updated"&&Environment.GetEnvironmentVariable("TEST_MODE") is ("crash" or "reverse"))return 6;
                UpdateInstaller.ConfirmStartup();
                File.WriteAllText(Path.Combine(home,"started"),args[0]+Core.MeterVersion.Build);
                return 0;
            }
            try{
                if(args[0]=="probe"){
                    if(UpdateInstaller.Updating())return 4;
                    return UpdateInstaller.InstallRestriction()==null?0:8;
                }
                if(UpdateInstaller.InstallRestriction() is {} why)throw new Exception(why);
                int build=args[0]=="third"?3:2;
                string setup=Path.Combine(home,$"setup{build}.exe");
                using var locked=new FileStream(setup,FileMode.Open,FileAccess.Read,FileShare.Read);
                if(args[0] is "cancel" or "orphan"){
                    using var cts=new CancellationTokenSource();
                    var task=UpdateInstaller.Launch(setup,build,cts.Token);
                    while(!UpdateInstaller.Updating()&&!task.IsCompleted)await Task.Delay(5);
                    if(task.IsCompleted)return 9;
                    if(args[0]=="orphan")System.Diagnostics.Process.GetCurrentProcess().Kill();
                    var watch=System.Diagnostics.Stopwatch.StartNew();
                    cts.Cancel();
                    try{await task;return 7;}catch(OperationCanceledException){}
                    if(UpdateInstaller.Updating()||watch.ElapsedMilliseconds>2500)return 6;
                    File.WriteAllText(Path.Combine(home,"elapsed"),watch.ElapsedMilliseconds.ToString());
                    Environment.SetEnvironmentVariable("TEST_MODE","retry");
                }
                if(args[0]=="extract"){
                    var task=UpdateInstaller.Launch(setup,build,Race.Token);
                    while(!File.Exists(Path.Combine(home,"extracting"))&&!task.IsCompleted)await Task.Delay(5);
                    Race.Cancel();
                    try{await task;return 7;}catch(OperationCanceledException){return 0;}
                }
                try{await UpdateInstaller.Launch(setup,build,Race.Token);}
                catch(OperationCanceledException)when(args[0]=="before"){return 0;}
                if(args[0]=="after"&&!Race.IsCancellationRequested)return 9;
                if(args[0]=="timeout")await Task.Delay(17000);
                return 0;
            }catch(Exception e){File.WriteAllText(Path.Combine(home,"error"),e.Message);return 5;}
        }
    }
}'''.replace('TEST_ID',product),'utf8')
    old,new=package(root,1),package(root,2)
    target=root/'中文 自选 安装目录'
    subprocess.run(f'"{old}" /S /D={target}',check=True,timeout=60,env=env)
    exe=target/(product+'.exe')
    assert exe.is_file() and (root/'shortcuts'/product/(product+'.lnk')).is_file()
    (target/'用户文件.txt').write_text('keep')
    (target/'edited.txt').write_text('changed')
    run(exe,'probe')
    def settled():
        for _ in range(100):
            if not list(root.glob('ns*.tmp')):return
            time.sleep(.05)
        raise AssertionError(list(root.glob('ns*.tmp')))
    def wait(path):
        for _ in range(200):
            if path.exists() and path.stat().st_size:return path.read_text()
            time.sleep(.05)
        raise AssertionError(str(path))
    (root/'data').mkdir(exist_ok=True)
    settings=root/'data/settings.json'
    settings.write_text('{}')
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER,base+'\\Run') as key:
        winreg.SetValueEx(key,product,0,winreg.REG_SZ,str(exe))
    def snapshot():
        return {p.relative_to(target):hashlib.sha256(p.read_bytes()).digest() for p in target.rglob('*') if p.is_file() and not p.relative_to(target).parts[0].startswith('.meter-')}
    def complete(build):
        payload=root/f'payload{build}'
        for p in payload.rglob('*'):
            if p.is_file():
                installed=target/p.relative_to(payload)
                assert installed.read_bytes()==p.read_bytes(),installed
        run(exe,'probe')
    before=snapshot()
    if lane=='race':
        for mode in ['extract','before','after']:
            env['TEST_MODE']=mode
            run(exe,mode)
            if mode=='extract':assert not (root/'result').exists()
            if mode=='before':assert wait(root/'result')=='11'
            if mode=='after':assert wait(root/'started')=='--updated2'
            settled()
            if mode!='after':assert snapshot()==before
            else:complete(2)
            print('PASS cancel',mode,flush=True)
        return
    if lane=='interrupt':
        for mode in ['mixed','missing','index','orphan']:
            env['TEST_MODE']=mode
            begin=time.monotonic()
            r=subprocess.run([exe,mode],env=env,timeout=15)
            if mode=='orphan':
                assert r.returncode!=0 and wait(root/'result')=='11'
                assert time.monotonic()-begin<4
            else:
                assert r.returncode==0 and wait(root/'killed')==mode
                (root/'killed').unlink()
            settled()
            assert snapshot()==before and exe.is_file()
            run(exe,'probe')
            print('PASS interrupted',mode,'old version intact',flush=True)
        assert list(target.glob('.meter-*'))
        env['TEST_MODE']='cancel'
        run(exe,'cancel')
        assert wait(root/'started')=='--updated2'
        settled()
        assert not list(target.glob('.meter-*'))
        complete(2)
        print('PASS cancel then immediate retry, gate released in',wait(root/'elapsed'),'ms; leftovers removed',flush=True)
        return
    if lane=='files':
        assert subprocess.run([root/'payload1'/(product+'.exe'),'probe'],env=env,timeout=10).returncode==8
        print('PASS portable preflight',flush=True)
        package(root,3)
        unknown=target/'.meter-my-documents'
        unknown.mkdir()
        (unknown/'0.new').write_text('keep')
        linked=target/('.meter-'+uuid.uuid4().hex)
        external=root/'junction-target'
        external.mkdir()
        (external/'0.new').write_text('keep')
        subprocess.run(['cmd.exe','/d','/c','mklink','/J',linked,external],check=True,stdout=subprocess.DEVNULL)
        try:
            for mode,build in [('success',2),('third',3)]:
                (root/'started').unlink(missing_ok=True)
                run(exe,mode)
                assert wait(root/'started')=='--updated'+str(build)
                settled()
                complete(build)
                assert (target/'case.txt').read_text()==str(build)
                assert (target/'edited.txt').read_text()=='changed'
                assert (target/'removed.txt').exists()==(build==3)
                assert (external/'0.new').read_text()=='keep' and (unknown/'0.new').read_text()=='keep'
                print('PASS case change, remove/re-add, user edit and junction preserved',build,flush=True)
        finally:
            linked.rmdir()
        return
    if lane=='reverse':
        env['TEST_MODE']='reverse'
        run(exe,'reverse')
        assert wait(root/'killed')=='reverse'
        settled()
        complete(2)
        assert (target/'zz-last.txt').read_text()=='2' and not (target/'removed.txt').exists()
        print('PASS interrupted rollback leaves complete new version',flush=True)
        return
    for conflict in ['zz-new.txt','zz-sub']:
        # Name collision and a late copy failure (file in place of a new directory).
        item=target/conflict
        item.write_text('user')
        saved=snapshot()
        conflictRun=subprocess.run([exe,'conflict'],env=env,timeout=60)
        assert conflictRun.returncode==5 and snapshot()==saved
        item.unlink()
        (root/'error').unlink(missing_ok=True)
        print('PASS prepare failure',conflict,flush=True)
    for mode,expected,restarted in [('timeout','11',None),('tamper','14','--update-failed1'),('locked','14','--update-failed1'),('crash','14','--update-failed1'),('success','0','--updated2')]:
        env['TEST_MODE']=mode
        result=root/'result'
        started=root/'started'
        result.unlink(missing_ok=True)
        started.unlink(missing_ok=True)
        with (target/'zz-last.txt' if mode=='locked' else settings).open('rb'):
            run(exe,mode)
            for _ in range(200):
                if result.exists() and (not restarted or started.exists()):break
                time.sleep(.1)
            time.sleep(.5)
            assert result.read_text()==expected,(mode,result.read_text())
            assert (started.read_text() if started.exists() else None)==restarted
        settled()
        assert not list(target.glob('.meter-*'))
        if mode!='success':
            assert snapshot()==before
            run(exe,'probe')
        else:complete(2)
        assert (target/'用户文件.txt').read_text()=='keep' and settings.read_text()=='{}'
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,base+'\\Run') as key:
            assert winreg.QueryValueEx(key,product)[0]==str(exe)
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,uninstall) as key:
            assert winreg.QueryValueEx(key,'DisplayVersion')[0]==('1.0.2' if mode=='success' else '1.0.1')
        print('PASS',mode,expected,restarted,flush=True)

if __name__=='__main__':
    if len(sys.argv)==1:
        start=time.monotonic()
        with ThreadPoolExecutor(max_workers=4) as pool:
            list(pool.map(lambda lane:run(sys.executable,__file__,lane),['baseline','interrupt','files','reverse','race']))
        print(f'PASS all update lanes in {time.monotonic()-start:.1f}s')
        sys.exit()
    try:
        with tempfile.TemporaryDirectory(prefix=product) as home:exercise(Path(home),sys.argv[1])
    finally:
        for key in [base+'\\Run',base,uninstall]:
            try:winreg.DeleteKey(winreg.HKEY_CURRENT_USER,key)
            except FileNotFoundError:pass
