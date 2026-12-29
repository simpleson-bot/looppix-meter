#!/usr/bin/env python3
"""Run the same core assertions without XCTest, for Command Line Tools-only Macs."""
import json,pathlib,platform,re,shutil,subprocess,tempfile
root=pathlib.Path(__file__).resolve().parents[1]
tests=root/'Tests/MeterCoreTests'
s='\n'.join(file.read_text(encoding='utf-8') for file in sorted(tests.glob('*Tests.swift')))
s=s.replace('import XCTest','import Foundation').replace('@testable import MeterCore','').replace('final class QuotaTests: XCTestCase','struct QuotaTests')
for path in (tests/'Fixtures').glob('*.json'):
    fixture=path.stem
    s=s.replace(
        f'Bundle.module.url(forResource: "{fixture}", withExtension: "json", subdirectory: "Fixtures")!',
        'URL(fileURLWithPath: '+json.dumps(str(path),ensure_ascii=False)+')'
    )
if 'Bundle.module' in s:
    raise RuntimeError('Missing fixture substitution')
checks='''
var count = 0
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "") { count += 1; if a != b { fatalError("Assertion failed: \\(a) != \\(b) \\(message)") } }
func XCTAssertTrue(_ a: Bool, _ message: String = "") { XCTAssertEqual(a, true, message) }
func XCTAssertFalse(_ a: Bool, _ message: String = "") { XCTAssertEqual(a, false, message) }
func XCTAssertNil<T>(_ a: T?, _ message: String = "") { count += 1; if a != nil { fatalError("Expected nil \\(message)") } }
'''
with tempfile.TemporaryDirectory(prefix='looppix-check-') as folder:
 p=pathlib.Path(folder)/'CoreChecks.swift'
 methods=re.findall(r'func (test\w+)\(\)( async)?( throws)?',s)
 calls=[('try ' if throws else '')+('await ' if asynchronous else '')+'tests.'+name+'()' for name,asynchronous,throws in methods]
 runner='\n@main struct CoreChecks { static func main() async throws {\nlet tests = QuotaTests()\n'
 p.write_text(checks+s+runner+'\n'.join(calls)+'\nprint("PASS: \\(count) assertions, '+str(len(methods))+' core scenarios")\n} }\n')
 binary=pathlib.Path(folder)/'meter-checks'
 # A plain program finds its resources in its own folder.
 shutil.copy(root/'Assets/place-names.json',folder)
 shutil.copy(root/'Assets/place-names-zh-Hant.json',folder)
 shutil.copytree(root/'Assets/i18n', pathlib.Path(folder)/'i18n')
 shutil.copy(root/'Windows/Assets/hosting-asns.bin',folder)
 # The same minimum system as in Package.swift, which a plain swiftc does not read.
 subprocess.run(['swiftc','-target',f'{platform.machine()}-apple-macosx14.0','-parse-as-library',*map(str,(root/'Sources/MeterCore').glob('*.swift')),str(p),'-o',str(binary)],check=True)
 subprocess.run([str(binary)],check=True)
