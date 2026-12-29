#!/usr/bin/env python3
"""Package already-published Windows payloads; never requires a Windows VM."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import hashlib,json,os,shutil,struct,subprocess,zipfile
ROOT=Path(__file__).resolve().parents[2]
from xml.etree import ElementTree
props=ElementTree.parse(ROOT/'Windows/Directory.Build.props')
VERSION=props.findtext('.//Version')
BUILD=props.findtext('.//MeterBuild')
# Windows NSIS defaults to the local ANSI code page. Unix NSIS uses UTF-8.
NSIS=['makensis','/INPUTCHARSET','UTF8','/OUTPUTCHARSET','UTF8'] if os.name=='nt' else ['makensis']
prefix='/' if os.name=='nt' else '-'
NSIS.extend([prefix+'DVERSION='+VERSION,prefix+'DBUILD='+BUILD])

def inventory(folder):
    # Files owned by this architecture only. A future update must not replace user files.
    index=folder/'meter-files.json'
    entries={p.relative_to(folder).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
             for p in sorted(folder.rglob('*')) if p.is_file() and p!=index}
    index.write_text(json.dumps(entries,indent=2),encoding='utf-8')

def extraction_script(folder,output):
    # Check cancellation between files instead of one uninterrupted File /r.
    lines=[]
    parent=None
    for file in sorted(p for p in folder.rglob('*') if p.is_file()):
        relative=str(file.relative_to(folder)).replace('/','\\').replace('$','$$')
        if parent!=file.parent:
            parent=file.parent
            path=relative.rpartition('\\')[0]
            lines.append('SetOutPath "$INSTDIR'+('\\'+path if path else '')+'"')
        lines.extend(['!insertmacro UpdateCheckpoint', 'File "${PAYLOAD}\\'+relative+'"'])
    lines.append('SetOutPath "$INSTDIR"')
    output.write_text('\n'.join(lines)+'\n',encoding='utf-8-sig')
    return str(output)

def copy_docs(folder):
    # Keep Simplified Chinese filenames unchanged for older uninstallers/updaters; add zh-Hant & en alongside.
    shutil.copy2(ROOT/'Windows/README.md',folder/'使用说明.md')
    shutil.copy2(ROOT/'Windows/Docs/隐私说明.md',folder/'隐私说明.md')
    shutil.copy2(ROOT/'Windows/README.zh-Hant.md',folder/'README.zh-Hant.md')
    shutil.copy2(ROOT/'Windows/README.en.md',folder/'README.en.md')
    shutil.copy2(ROOT/'Windows/Docs/Privacy.zh-Hant.md',folder/'Privacy.zh-Hant.md')
    shutil.copy2(ROOT/'Windows/Docs/Privacy.en.md',folder/'Privacy.en.md')
    shutil.copy2(ROOT/'LICENSE',folder/'LICENSE')
    shutil.copy2(ROOT/'TRADEMARKS.md',folder/'TRADEMARKS.md')

def package(arch):
    folder=ROOT/f'.build/windows-publish/win-{arch}'
    assert (folder/'LooppixMeter.exe').is_file()
    copy_docs(folder)
    shutil.copytree(ROOT/'Windows/Assets/Notices',folder/'Notices',dirs_exist_ok=True)
    inventory(folder)
    files=sorted(p for p in folder.rglob('*') if p.is_file())
    lines=['; Generated from the exact payload. Do not remove unrelated user files.']
    for p in files:
        rel=str(p.relative_to(folder)).replace('/','\\').replace('$','$$')
        lines.append('Delete "$INSTDIR\\'+rel+'"')
    for p in sorted((p for p in folder.rglob('*') if p.is_dir()),key=lambda p:len(p.parts),reverse=True):
        lines.append('RMDir "$INSTDIR\\'+str(p.relative_to(folder)).replace('/','\\')+'"')
    (ROOT/f'Windows/Scripts/uninstall-files-{arch}.nsh').write_text('\n'.join(lines)+'\n',encoding='utf-8')
    with zipfile.ZipFile(ROOT/f'dist/Looppix-Meter-{VERSION}-beta-windows-{arch}-portable.zip','w',zipfile.ZIP_DEFLATED) as z:
        for p in files:z.write(p,'Looppix Meter/'+str(p.relative_to(folder)))
    prefix='/' if os.name=='nt' else '-'
    extract=extraction_script(folder,ROOT/f'.build/extract-{arch}.nsh')
    result=subprocess.run([*NSIS,prefix+f'DEXTRACT={extract}',prefix+'V2',prefix+'WX',prefix+f'DARCH={arch}',prefix+f'DPAYLOAD={folder}',str(ROOT/'Windows/Scripts/installer.nsi')],cwd=ROOT,capture_output=True,encoding='utf-8')
    (ROOT/f'Windows/Docs/installer-{arch}.log').write_text(result.stdout+result.stderr,encoding='utf-8')
    result.check_returncode()
    return arch

def package_universal():
    """One native-architecture branch per install; keep old released packages intact."""
    stages={}
    shipped_files=set()
    shipped_dirs=set()
    for arch,machine in [('x64',0x8664),('arm64',0xaa64)]:
        source=ROOT/f'.build/windows-publish/win-{arch}'
        folder=ROOT/f'.build/windows-universal-publish/win-{arch}'
        for name in ['LooppixMeter.exe','coreclr.dll','clrjit.dll','e_sqlite3.dll','libSkiaSharp.dll','libHarfBuzzSharp.dll']:
            data=(source/name).read_bytes()
            offset=struct.unpack_from('<I',data,0x3c)[0]
            assert data[:2]==b'MZ' and data[offset:offset+4]==b'PE\0\0'
            assert struct.unpack_from('<H',data,offset+4)[0]==machine,(arch,name)
        if folder.exists():shutil.rmtree(folder)
        shutil.copytree(source,folder)
        copy_docs(folder)
        shutil.copytree(ROOT/'Windows/Assets/Notices',folder/'Notices',dirs_exist_ok=True)
        inventory(folder)
        stages[arch]=folder
        shipped_files.update(p.relative_to(folder) for p in folder.rglob('*') if p.is_file())
        shipped_dirs.update(p.relative_to(folder) for p in folder.rglob('*') if p.is_dir())
    lines=['; Union of both published manifests; remove only product-owned files.']
    for rel in sorted(shipped_files):
        lines.append('Delete "$INSTDIR\\'+str(rel).replace('/','\\').replace('$','$$')+'"')
    for rel in sorted(shipped_dirs,key=lambda p:(len(p.parts),str(p)),reverse=True):
        lines.append('RMDir "$INSTDIR\\'+str(rel).replace('/','\\').replace('$','$$')+'"')
    (ROOT/'Windows/Scripts/uninstall-files-universal.nsh').write_text('\n'.join(lines)+'\n',encoding='utf-8')
    prefix='/' if os.name=='nt' else '-'
    command=[*NSIS,prefix+'V2',prefix+'WX',prefix+'DARCH=universal',prefix+f'DPAYLOAD_X64={stages["x64"]}',prefix+f'DPAYLOAD_ARM64={stages["arm64"]}',str(ROOT/'Windows/Scripts/installer.nsi')]
    result=subprocess.run(command,cwd=ROOT,capture_output=True,encoding='utf-8')
    (ROOT/'Windows/Docs/installer-universal.log').write_text(result.stdout+result.stderr,encoding='utf-8')
    result.check_returncode()
    return 'universal'

def source_and_hashes(universal=True):
    source_name=f'Looppix-Meter-{VERSION}-windows-universal-source.zip' if universal else f'Looppix-Meter-{VERSION}-windows-source.zip'
    with zipfile.ZipFile(ROOT/'dist'/source_name,'w',zipfile.ZIP_DEFLATED) as z:
        for p in sorted((ROOT/'Windows').rglob('*')):
            rel=p.relative_to(ROOT)
            if p.is_file() and (p.name=='mark-paths.json' or p.suffix.lower() in {'.cs','.csproj','.props','.manifest','.ico','.png','.svg','.txt','.md','.py','.nsi','.nsh','.ps1','.sh'}) and not any(x in {'bin','obj','.DS_Store','__pycache__'} for x in rel.parts):z.write(p,rel)
        for p in [ROOT/'LICENSE',ROOT/'TRADEMARKS.md',ROOT/'Assets/looppix-mark.svg',ROOT/'Assets/mark-paths.json',ROOT/'Assets/place-names.json',ROOT/'Assets/place-names-zh-Hant.json',ROOT/'Assets/i18n/zh-Hans.json',ROOT/'Assets/i18n/zh-Hant.json',ROOT/'Assets/i18n/en.json',ROOT/'Windows/Assets/hosting-asns.bin']:z.write(p,p.relative_to(ROOT))
        checks=ROOT/'Windows/LooppixMeter.Checks/LooppixMeter.Checks.csproj'
        fixtures=ROOT/'Tests/MeterCoreTests/Fixtures'
        for item in ElementTree.parse(checks).iter('None'):
            p=(checks.parent/item.get('Include','')).resolve()
            if p.parent==fixtures:z.write(p,p.relative_to(ROOT))
    files=sorted(p for p in (ROOT/'dist').glob(f'Looppix-Meter-{VERSION}-*') if 'windows' in p.name)
    result={p.name:{'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in files}
    (ROOT/'dist/WINDOWS-SHA256SUMS.txt').write_text('\n'.join(v['sha256']+'  '+name for name,v in result.items())+'\n',encoding='utf-8')
    (ROOT/'Windows/Docs/package-check.json').write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
    return result

if __name__=='__main__':
    import sys
    (ROOT/'dist').mkdir(exist_ok=True)
    universal='--single-arch' not in sys.argv
    if '--source-only' not in sys.argv:
        if universal:
            print('Packaged:',package_universal())
        else:
            with ThreadPoolExecutor(max_workers=2) as pool:
                print('Packaged:',list(pool.map(package,['x64','arm64'])))
    print(json.dumps(source_and_hashes(universal),indent=2))
