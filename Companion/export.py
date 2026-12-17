#!/usr/bin/env python3
"""Export only quota numbers. Never forward prompts, account data, or credentials."""
import json,math,time,os,sys,subprocess,signal,tempfile,pathlib

def collect():
    child=subprocess.Popen(['codex','app-server'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True)
    def timeout(*_): raise TimeoutError()
    signal.signal(signal.SIGALRM,timeout);signal.alarm(25)
    try:
        def call(method,params,i=None):
            obj={'method':method,'params':params}
            if i is not None: obj['id']=i
            child.stdin.write(json.dumps(obj)+'\n');child.stdin.flush()
            if i is None:return
            for line in child.stdout:
                r=json.loads(line)
                if r.get('id')==i:return r['result']
            raise ValueError()
        call('initialize',{'clientInfo':{'name':'quota_float','title':'QuotaFloat','version':'1.0'}},1)
        call('initialized',{})
        return call('account/rateLimits/read',{},2)
    finally:
        signal.alarm(0);child.terminate()
        try:child.wait(3)
        except subprocess.TimeoutExpired:child.kill();child.wait()

def export(source,raw,now):
    result={'source':source,'captured':now,'windows':[]}
    if source=='codex':
        pool=(raw.get('rateLimitsByLimitId') or {}).get('codex') or raw.get('rateLimits') or {}
        if pool.get('limitId') not in (None,'codex'):raise ValueError()
        rows=[(d.get('windowDurationMins'),d.get('usedPercent'),d.get('resetsAt')) for d in (pool.get('primary'),pool.get('secondary')) if isinstance(d,dict)]
    elif source=='claude':
        pool=raw.get('rate_limits') or {};rows=[]
        for k,n in [('five_hour',300),('seven_day',10080)]:
            d=pool.get(k) or {};rows.append((n,d.get('used_percentage'),d.get('resets_at')))
    else: raise ValueError()
    for n,u,t in rows:
        if type(n)!=int or n not in (300,10080) or type(u) not in (float,int) or not 0<=u<=100:continue
        if type(t) not in (float,int) or not now<t<=now+32*86400:continue
        if any(w['minutes']==n for w in result['windows']):raise ValueError()
        result['windows'].append(dict(minutes=n,left=math.floor(100-u),reset=int(t)))
    if not result['windows']:raise ValueError()
    return result

def main():
    source,target=sys.argv[1:]; dest=pathlib.Path(target)
    if dest.suffix!='.json' or dest.is_symlink():raise ValueError()
    if dest.exists():
        previous=json.loads(dest.read_text())
        if set(previous)!={'source','captured','windows'} or previous['source']!=source:raise ValueError()
    raw=collect() if source=='codex' else json.load(sys.stdin)
    payload=export(source,raw,int(time.time()))
    with tempfile.NamedTemporaryFile('w',dir=dest.parent,delete=False) as f:
        json.dump(payload,f);f.flush();os.fsync(f.fileno())
    os.replace(f.name,dest)
    if source=='claude':print(' · '.join(str(w['left'])+'%' for w in payload['windows']))
if __name__=='__main__':
    try:main()
    except Exception:print('QuotaFloat: no new quota snapshot',file=sys.stderr);sys.exit(1)
