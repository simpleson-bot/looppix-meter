"""Windows x64 only: build two disposable NSIS products and exercise the real handoff."""
import hashlib, os, subprocess, tempfile, time, uuid, winreg
from pathlib import Path
from package import ROOT, NSIS, inventory

product='MeterTest'+uuid.uuid4().hex[:12]
base='Software\\'+product
uninstall='Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\'+product
scripts=ROOT/'Windows/Scripts'
env=os.environ.copy()
env.pop('METER_UPDATE_SESSION',None)

def run(*args):
    subprocess.run(args,check=True,timeout=90,env=env)

def package(root,build):
    folder=root/f'payload{build}'
    run('dotnet','publish',root/'test.csproj','-c','Release','-o',folder,
        f'-p:Version=1.0.{build}',f'-p:FileVersion=1.0.{build}.{build}')
    (folder/'zz-last.txt').write_text(str(build))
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
    script='\n'.join(f'OutFile "{setup}"' if line.startswith('OutFile ') else line for line in script.splitlines())
    for forbidden in ('LooppixMeter','Looppix Meter',r'Software\Looppix',r'CurrentVersion\Run','$SMPROGRAMS','$LOCALAPPDATA'):
        if forbidden in script:raise RuntimeError('Isolation check failed')
    (root/'test.nsi').write_text(script,'utf8')
    (root/'uninstall-files-x64.nsh').write_text('; Test only\n')
    run(*[x for x in NSIS if not x.startswith(('/DVERSION','/DBUILD'))],'/WX','/V2',
        '/DARCH=x64',f'/DVERSION=1.0.{build}',f'/DBUILD={build}',f'/DPAYLOAD={folder}',root/'test.nsi')
    return setup

def exercise(root):
    env.update(TEST_ROOT=str(root),TEMP=str(root),TMP=str(root))
    (root/'test.csproj').write_text(f'''<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup>
    <TargetFramework>net10.0-windows</TargetFramework><OutputType>WinExe</OutputType>
    <AssemblyName>{product}</AssemblyName><ImplicitUsings>enable</ImplicitUsings><Nullable>enable</Nullable>
    </PropertyGroup><ItemGroup><Compile Include="{ROOT/'Windows/LooppixMeter.Desktop/UpdateInstaller.cs'}"/></ItemGroup></Project>''','utf8')
    (root/'Program.cs').write_text(r'''
namespace LooppixMeter.Core {
    sealed class UpdateError(string msg):Exception(msg);
    static class MeterVersion {
        static Version Number=>typeof(MeterVersion).Assembly.GetName().Version!;
        internal static string Name=>Number.ToString(3);
        internal static int Build=>Number.Build;
    }
}
namespace LooppixMeter.Desktop {
    static class Program {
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
                if(args[0]=="--updated"&&Environment.GetEnvironmentVariable("TEST_MODE")=="crash")return 6;
                UpdateInstaller.ConfirmStartup();
                File.WriteAllText(Path.Combine(home,"started"),args[0]+Core.MeterVersion.Build);
                return 0;
            }
            try{
                string setup=Path.Combine(home,"setup2.exe");
                using var locked=new FileStream(setup,FileMode.Open,FileAccess.Read,FileShare.Read);
                await UpdateInstaller.Launch(setup,2,CancellationToken.None);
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
    (root/'data').mkdir(exist_ok=True)
    settings=root/'data/settings.json'
    settings.write_text('{}')
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER,base+'\\Run') as key:
        winreg.SetValueEx(key,product,0,winreg.REG_SZ,str(exe))
    def snapshot():
        return {p.relative_to(target):hashlib.sha256(p.read_bytes()).digest() for p in target.rglob('*') if p.is_file()}
    before=snapshot()
    for conflict in ['zz-new.txt','zz-sub']:
        # Name collision and a late copy failure (file in place of a new directory).
        item=target/conflict
        item.write_text('user')
        saved=snapshot()
        conflictRun=subprocess.run([exe,'conflict'],env=env,timeout=60)
        assert conflictRun.returncode==5 and snapshot()==saved
        item.unlink()
        print('PASS prepare failure',conflict,flush=True)
    for mode,expected,restarted in [('timeout','11',None),('locked','14','--update-failed1'),('crash','14','--update-failed1'),('success','0','--updated2')]:
        env['TEST_MODE']=mode
        result=root/'result'
        started=root/'started'
        result.unlink(missing_ok=True)
        started.unlink(missing_ok=True)
        with (target/'zz-last.txt' if mode=='locked' else settings).open('rb'):
            try:run(exe,mode)
            except subprocess.CalledProcessError:
                if (root/'error').exists():print((root/'error').read_text('utf8'))
                raise
            for _ in range(200):
                if result.exists() and (not restarted or started.exists()):break
                time.sleep(.1)
            time.sleep(.5)
            assert result.read_text()==expected,(mode,result.read_text())
            assert (started.read_text() if started.exists() else None)==restarted
        if mode!='success':assert snapshot()==before
        else:assert (target/'zz-last.txt').read_text()=='2'
        assert (target/'用户文件.txt').read_text()=='keep' and settings.read_text()=='{}'
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,base+'\\Run') as key:
            assert winreg.QueryValueEx(key,product)[0]==str(exe)
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,uninstall) as key:
            assert winreg.QueryValueEx(key,'DisplayVersion')[0]==('1.0.2' if mode=='success' else '1.0.1')
        print('PASS',mode,expected,restarted,flush=True)

if __name__=='__main__':
    try:
        with tempfile.TemporaryDirectory(prefix=product) as home:exercise(Path(home))
    finally:
        for key in [base+'\\Run',base,uninstall]:
            try:winreg.DeleteKey(winreg.HKEY_CURRENT_USER,key)
            except FileNotFoundError:pass
