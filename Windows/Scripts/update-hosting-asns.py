#!/usr/bin/env python3
"""Rebuilds the built-in list of hosting networks (Windows/Assets/hosting-asns.bin) and its notice.

Source: https://github.com/ipverse/as-metadata , file as.json, licence CC0 1.0. Download as.json at a fixed commit
yourself, outside this repository, then run:

    python Windows/Scripts/update-hosting-asns.py <as.json> --commit <sha> --date <yyyy-mm-dd>

Only the AS numbers with category "hosting" are kept: no names, no countries. Nothing is downloaded here, and the
program never downloads the list either. Layout of the result, all numbers little endian:

    8 bytes "LPXASN01" | 4 bytes count | 32 bytes SHA-256 of the rest | ascending differences as LEB128
"""
import argparse,hashlib,json,re,struct
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
TARGET=ROOT/'Windows/Assets/hosting-asns.bin'
NOTICE=ROOT/'Windows/Assets/Notices/ipverse-as-metadata.txt'
# Hetzner must be there, large access providers must not. A list failing this is not usable.
LISTED={24940,213230,215859}
UNLISTED={7922,21928,4713,17676,4760,3462,2856,3320,9506,3257}

def encode(numbers):
    body=bytearray();last=0
    for number in numbers:
        step=number-last;last=number
        while step>=0x80:body.append(step&0x7f|0x80);step>>=7
        body.append(step)
    return b'LPXASN01'+struct.pack('<I',len(numbers))+hashlib.sha256(body).digest()+bytes(body)

def main():
    parser=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('source',type=Path);parser.add_argument('--commit',required=True);parser.add_argument('--date',required=True)
    args=parser.parse_args()
    if not re.fullmatch('[0-9a-f]{40}',args.commit) or not re.fullmatch(r'\d{4}-\d\d-\d\d',args.date):parser.error('full commit id and yyyy-mm-dd expected')
    raw=args.source.read_bytes()
    numbers=sorted({x['asn'] for x in json.loads(raw) if (x.get('metadata') or {}).get('category')=='hosting'})
    if not 5000<=len(numbers)<=50000 or not all(type(n) is int and 0<n<2**32 for n in numbers):raise SystemExit(f'Unexpected list of {len(numbers)}')
    if LISTED-set(numbers) or UNLISTED&set(numbers):raise SystemExit(f'Missing {LISTED-set(numbers)}, unexpected {UNLISTED&set(numbers)}')
    data=encode(numbers);TARGET.write_bytes(data)
    # The git object id lets anyone compare the input with the file in that commit.
    blob=hashlib.sha1(b'blob %d\0'%len(raw)+raw).hexdigest()
    NOTICE.write_text(f'''ipverse/as-metadata
https://github.com/ipverse/as-metadata
License: CC0 1.0 Universal (public domain dedication)
https://creativecommons.org/publicdomain/zero/1.0/

Looppix Meter contains the AS numbers marked "hosting" in as.json, as numbers only.
Commit: {args.commit}
Date: {args.date}
as.json git object: {blob}
Numbers: {len(numbers)}
hosting-asns.bin SHA-256: {hashlib.sha256(data).hexdigest()}
''',encoding='utf-8',newline='\n')
    print(len(numbers),'numbers,',len(data),'bytes')

if __name__=='__main__':main()
