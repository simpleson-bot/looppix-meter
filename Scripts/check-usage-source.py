#!/usr/bin/env python3
"""Independent read-only audit. Prints aggregate numbers only, never prompts/IDs/account fields."""
import json, os
from pathlib import Path
home = Path(os.environ.get('CODEX_HOME', str(Path.home()/'.codex')))
settled = {}; reasons = {}; files = 0
for folder in ['sessions','archived_sessions']:
 for path in (home/folder).rglob('*.jsonl'):
  files += 1; previous = None; pending = None
  with path.open('rb') as handle:
   while True:
    raw = handle.readline(2*1024*1024+1)
    if not raw: break
    if not raw.endswith(b'\n'):
     while raw and not raw.endswith(b'\n'): raw=handle.readline(2*1024*1024+1)
     continue
    if b'"event_msg"' not in raw[:256]: continue
    try: record=json.loads(raw)
    except (ValueError,UnicodeDecodeError): continue
    p=record.get('payload',{}); kind=p.get('type')
    if kind=='task_started':
     if not pending or pending['id'] != p.get('turn_id'): pending={'id':p.get('turn_id'),'tokens':0,'partial':False,'sample':False}
    elif kind=='token_count':
     info=p.get('info') or {}; total=info.get('total_token_usage')
     if not total or not all(isinstance(total.get(k),int) and total[k]>=0 for k in ['input_tokens','output_tokens']): continue
     now=tuple(total.get(k,0) for k in ['input_tokens','cached_input_tokens','output_tokens'])
     last=info.get('last_token_usage') or {}; lastpair=(last.get('input_tokens',0),last.get('output_tokens',0))
     if previous is not None and all(a>=b for a,b in zip(now,previous)):
      delta=(now[0]-previous[0])+(now[2]-previous[2])
     elif previous is None and now[0]==lastpair[0] and now[2]==lastpair[1]: delta=now[0]+now[2]
     else:
      delta=sum(lastpair)
      if pending: pending['partial']=True
     previous=now
     if pending: pending['tokens']+=delta;pending['sample']=True
    elif kind in ('task_complete','turn_aborted') and pending and pending['id']==p.get('turn_id'):
     pending['partial'] |= not pending['sample']
     old=settled.get(pending['id'])
     if not old or (old['partial'] and not pending['partial']) or (old['partial']==pending['partial'] and old['tokens']<pending['tokens']):settled[pending['id']]=pending.copy()
     pending=None
print(json.dumps({'files':files,'tasks':len(settled),'tokens':sum(t['tokens'] for t in settled.values()),'partial':sum(t['partial'] for t in settled.values())},sort_keys=True))
