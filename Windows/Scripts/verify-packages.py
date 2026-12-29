#!/usr/bin/env python3
from pathlib import Path
import hashlib,json,os,shutil,struct,subprocess,sys,tempfile,zipfile
ROOT=Path(__file__).resolve().parents[2]
from package import NSIS,VERSION,BUILD
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def pe(p):
 data=p.read_bytes();assert data[:2]==b'MZ';offset=struct.unpack_from('<I',data,0x3c)[0];assert data[offset:offset+4]==b'PE\0\0';return struct.unpack_from('<H',data,offset+4)[0]

BUNDLED_DOCS=['使用说明.md','隐私说明.md','README.zh-Hant.md','README.en.md','Privacy.zh-Hant.md','Privacy.en.md','LICENSE','TRADEMARKS.md']

def verify_version(folder):
 manifest=f'<assemblyIdentity version="{VERSION}.{BUILD}" name="Looppix.Meter"/>'.encode()
 assert manifest in (folder/'LooppixMeter.exe').read_bytes(),folder
 files=json.loads((folder/'meter-files.json').read_text(encoding='utf-8'))
 assert {p.relative_to(folder).as_posix():sha(p) for p in folder.rglob('*') if p.is_file() and p.name!='meter-files.json'}==files
 for doc in BUNDLED_DOCS:
  assert doc in files,(folder,doc)

def verify_universal():
 setup=ROOT/f'dist/Looppix-Meter-{VERSION}-beta-windows-Setup.exe'
 stages={arch:ROOT/f'.build/windows-universal-publish/win-{arch}' for arch in ['x64','arm64']}
 prefix='/' if os.name=='nt' else '-'
 # Inspect the actual expanded NSIS script, including the installed x64.nsh macros.
 command=[*NSIS,prefix+'PPO',prefix+'DARCH=universal',prefix+f'DPAYLOAD_X64={stages["x64"]}',prefix+f'DPAYLOAD_ARM64={stages["arm64"]}',str(ROOT/'Windows/Scripts/installer.nsi')]
 expanded=subprocess.run(command,cwd=ROOT,capture_output=True,encoding='utf-8',check=True).stdout
 (ROOT/'.build/windows-universal-preprocessed.nsi').write_text(expanded,encoding='utf-8')
 initialization=expanded.split('Function .onInit',1)[1].split('FunctionEnd',1)[0]
 assert 'IsWow64Process2' in initialization
 assert '43620' in initialization and '34404' in initialization
 assert 'GetUserDefaultUILanguage' in initialization
 assert 'StrCpy $MeterArch "arm64"' in initialization
 assert 'StrCpy $MeterArch "x64"' in initialization
 assert 'SetErrorLevel 2' in initialization and 'MSG_UNSUPPORTED_32BIT' in initialization and '32 位 Windows' in expanded
 assert str(stages['arm64']) in expanded and str(stages['x64']) in expanded
 # Check the actual ownership gates before any migration or deletion.
 lines=[line.strip() for line in expanded.splitlines()]
 run=r'HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "LooppixMeter"'
 meter=r'HKCU "Software\Looppix\Meter"'
 uninstall=r'HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\LooppixMeter"'
 def guarded(action,guards):
  assert lines.count(action)==1,action
  i=lines.index(action)
  assert lines[i-len(guards):i]==guards,action
 guarded('WriteRegStr '+run+r""" '$\"$INSTDIR\LooppixMeter.exe$\"'""",[
  'ReadRegStr $2 '+meter+' "InstallDir"','ReadRegStr $3 '+run,'StrCmp $2 "" +3',
  r"""StrCmp $3 '$\"$2\LooppixMeter.exe$\"' 0 +2"""])
 guarded('DeleteRegValue '+run,['ReadRegStr $3 '+run,r"""StrCmp $3 '$\"$INSTDIR\LooppixMeter.exe$\"' 0 +2"""])
 guarded('DeleteRegKey '+meter,['ReadRegStr $2 '+meter+' "InstallDir"','StrCmp $2 "$INSTDIR" 0 +2'])
 guarded('DeleteRegKey '+uninstall,['ReadRegStr $3 '+uninstall+' "UninstallString"',r"""StrCmp $3 '$\"$INSTDIR\Uninstall.exe$\"' 0 keepShortcuts"""])
 temporary=Path(tempfile.mkdtemp(prefix='looppix-universal-check-'))
 try:
  # Both branches install to the same path. Preserve duplicate archive names
  # instead of letting the second branch overwrite the first during auditing.
  run=subprocess.run([shutil.which('7zz') or '7z','x','-sccUTF-8','-aou','-y','-o'+str(temporary),str(setup)],capture_output=True,encoding='utf-8',check=True)
  (ROOT/'Windows/Docs/extract-universal.log').write_text(run.stdout+run.stderr,encoding='utf-8')
  extracted={}
  for p in temporary.rglob('*'):
   if p.is_file():extracted.setdefault(sha(p),[]).append(p)
  result={}
  for arch,machine in [('x64',0x8664),('arm64',0xaa64)]:
   folder=stages[arch];verify_version(folder);files=[p for p in folder.rglob('*') if p.is_file()]
   for p in files:assert sha(p) in extracted,(arch,str(p.relative_to(folder)))
   native={}
   for name in ['LooppixMeter.exe','coreclr.dll','clrjit.dll','e_sqlite3.dll','libSkiaSharp.dll','libHarfBuzzSharp.dll']:
    assert pe(folder/name)==machine
    assert any(pe(p)==machine for p in extracted[sha(folder/name)])
    native[name]=hex(machine)
   for name in ['LooppixMeter.exe','LooppixMeter.dll','LooppixMeter.Core.dll']:
    assert sha(folder/name)==sha(ROOT/f'.build/windows-publish/win-{arch}'/name)
   result[arch]={'payloadFilesVerified':len(files),'nativeMachines':native,'applicationCodeUnchanged':True}
  expected={str(p.relative_to(folder)).replace('/','\\') for folder in stages.values() for p in folder.rglob('*') if p.is_file()}
  actual=(ROOT/'Windows/Scripts/uninstall-files-universal.nsh').read_text(encoding='utf-8')
  actual_files={line[len('Delete "$INSTDIR\\'):-1].replace('$$','$') for line in actual.splitlines() if line.startswith('Delete "$INSTDIR\\')}
  assert actual_files==expected
  for doc in BUNDLED_DOCS:
   assert doc in actual_files,('uninstall missing doc',doc)
  out={'installer':setup.name,'bytes':setup.stat().st_size,'sha256':sha(setup),'expandedNativeArchitectureDetectionChecked':True,'registryGuardsChecked':True,'unsupported32BitBranchChecked':True,'singleInstallWizard':True,'bundledDocsVerified':BUNDLED_DOCS,'uninstallManifestFiles':len(expected),'payloads':result,'windowsExecuted':False}
  (ROOT/'Windows/Docs/universal-extraction-check.json').write_text(json.dumps(out,indent=2)+'\n',encoding='utf-8')
  print(json.dumps(out,indent=2))
 finally:shutil.rmtree(temporary)

if '--single-arch' not in sys.argv:
 verify_universal()
 raise SystemExit(0)
result={}
for arch,machine in [('x64',0x8664),('arm64',0xaa64)]:
 setup=ROOT/f'dist/Looppix-Meter-{VERSION}-beta-windows-{arch}-Setup.exe';portable=ROOT/f'dist/Looppix-Meter-{VERSION}-beta-windows-{arch}-portable.zip';payload=ROOT/f'.build/windows-publish/win-{arch}'
 verify_version(payload)
 with zipfile.ZipFile(portable) as archive:
  assert archive.testzip() is None
  assert archive.read('Looppix Meter/LooppixMeter.exe')==(payload/'LooppixMeter.exe').read_bytes()
 temporary=Path(tempfile.mkdtemp(prefix='looppix-installer-check-'))
 try:
  run=subprocess.run([shutil.which('7zz') or '7z','x','-sccUTF-8','-y','-o'+str(temporary),str(setup)],capture_output=True,encoding='utf-8',check=True)
  (ROOT/f'Windows/Docs/extract-{arch}.log').write_text(run.stdout+run.stderr,encoding='utf-8')
  files=[p for p in payload.rglob('*') if p.is_file()]
  for p in files:
   installed=temporary/p.relative_to(payload)
   assert installed.is_file(),str(installed)
   assert sha(installed)==sha(p),str(p)
  machines={}
  for name in ['LooppixMeter.exe','coreclr.dll','clrjit.dll','e_sqlite3.dll','libSkiaSharp.dll','libHarfBuzzSharp.dll']:
   assert pe(temporary/name)==machine,(name,hex(pe(temporary/name)))
   machines[name]=hex(machine)
  for doc in BUNDLED_DOCS:
   assert (temporary/doc).is_file(),('missing doc in single-arch installer',arch,doc)
  result[arch]={'installerSHA256':sha(setup),'payloadFilesMatch':len(files),'portableZIPIntegrity':True,'PEMachines':machines,'installerFormat':'NSIS 3 Unicode','windowsExecuted':False,'thirdPartyNoticesIncluded':(temporary/'Notices/Avalonia-MIT.txt').is_file(),'bundledDocsVerified':BUNDLED_DOCS}
 finally:shutil.rmtree(temporary)
(ROOT/'Windows/Docs/extraction-check.json').write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print(json.dumps(result,indent=2))
