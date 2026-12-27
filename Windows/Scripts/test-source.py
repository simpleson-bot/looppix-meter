"""Build the checks from a freshly extracted source-only release."""
from pathlib import Path
import shutil, subprocess, sys, tempfile, zipfile

root=Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as temp:
    work=Path(temp)
    for folder in ['Windows','Assets','Tests/MeterCoreTests/Fixtures']:
        shutil.copytree(root/folder,work/folder,ignore=shutil.ignore_patterns('obj','bin','__pycache__'))
    subprocess.run([sys.executable,work/'Windows/Scripts/package.py','--source-only'],check=True)
    with zipfile.ZipFile(next((work/'dist').glob('*-source.zip'))) as archive:
        archive.extractall(work/'clean')
    subprocess.run(['dotnet','build','Windows/LooppixMeter.Checks','-c','Release',*sys.argv[1:]],
                   cwd=work/'clean',check=True)
