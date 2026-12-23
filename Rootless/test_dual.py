from itertools import product
from pathlib import Path
s=Path('Rootless/HUD/QuotaHUD.m').read_text()
assert 'QHRowCapacity=9' in s and 'if(slot==QHClaudeSlot)' in s and 'week=QHValue(data,now,1,&weekETA)' in s
assert 'CL·周' in s and 'CL·5h' in s
assert s.count('r<QHRowCapacity')==3
n=0
for mask,windows,mode,turn in product(range(1,256), range(4),['expand','all','rotate','pinClaude','pinMix','other'],range(4)):
 selected=[i for i in range(8) if mask>>i&1 and (i!=1 or windows)]
 if not selected:continue
 if mode=='rotate':selected=[selected[(turn//2)%len(selected)]]
 if mode=='pinClaude':selected=[1]
 if mode=='pinMix':selected=[0,1,3,7]
 if mode=='other':selected=[0,3]
 rows=[]
 for v in selected:
  if v==1 and mask&2 and windows:rows.extend((v,x) for x in [0,1] if windows>>x&1)
  else:rows.append((v,None))
 assert len(rows)<=9 and len(rows)==len(selected)+int(1 in selected and bool(mask&2) and windows==3)
 assert [v for v,x in rows if x!=1 or windows==2]==selected
 n+=1
print(n,'provider/period model cases passed')
