#!/usr/bin/env python3
"""Run the same core assertions without XCTest, for Command Line Tools-only Macs."""
import pathlib,re,subprocess,tempfile
root=pathlib.Path(__file__).resolve().parents[1]
s=(root/'Tests/MeterCoreTests/QuotaTests.swift').read_text().replace('import XCTest','import Foundation').replace('@testable import MeterCore','').replace('final class QuotaTests: XCTestCase','struct QuotaTests')
for fixture in ['quota-cases', 'antigravity-quota-cases', 'purity-cases']:
    s=s.replace(
        f'Bundle.module.url(forResource: "{fixture}", withExtension: "json", subdirectory: "Fixtures")!',
        'URL(fileURLWithPath: '+str(root/f'Tests/MeterCoreTests/Fixtures/{fixture}.json').__repr__().replace("'",'"')+')'
    )
checks='''
var count = 0
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "") { count += 1; if a != b { fatalError("Assertion failed: \\(a) != \\(b) \\(message)") } }
func XCTAssertTrue(_ a: Bool, _ message: String = "") { XCTAssertEqual(a, true, message) }
func XCTAssertFalse(_ a: Bool, _ message: String = "") { XCTAssertEqual(a, false, message) }
func XCTAssertNil<T>(_ a: T?, _ message: String = "") { count += 1; if a != nil { fatalError("Expected nil \\(message)") } }
'''
with tempfile.TemporaryDirectory(prefix='looppix-check-') as folder:
 p=pathlib.Path(folder)/'main.swift'
 methods=re.findall(r'func (test\w+)\(',s)
 p.write_text(checks+s+'\nlet tests = QuotaTests()\n'+'\n'.join(('try ' if re.search(r'func '+m+r'\(\) throws',s) else '')+'tests.'+m+'()' for m in methods)+'\nprint("PASS: \\(count) assertions, '+str(len(methods))+' core scenarios")\n')
 binary=pathlib.Path(folder)/'meter-checks'
 subprocess.run(['swiftc',*map(str,(root/'Sources/MeterCore').glob('*.swift')),str(p),'-o',str(binary)],check=True)
 subprocess.run([str(binary)],check=True)
