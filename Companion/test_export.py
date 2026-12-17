import export,json,unittest,io,sys,tempfile,pathlib,time,contextlib
from unittest.mock import patch
now=1900000000
class QuotaTest(unittest.TestCase):
 def test_codex(self):
  raw={'rateLimitsByLimitId':{'codex':{'primary':{'windowDurationMins':300,'usedPercent':42,'resetsAt':now+600},'secondary':{'windowDurationMins':10080,'usedPercent':100,'resetsAt':now+100000}}},'private':'never'}
  output=export.export('codex',raw,now)
  self.assertEqual([w['left'] for w in output['windows']],[58,0]);self.assertNotIn('never',str(output))
 def test_claude(self):
  raw={'rate_limits':{'five_hour':{'used_percentage':5.2,'resets_at':now+14400},'seven_day':{'used_percentage':0,'resets_at':now+600000}}}
  self.assertEqual([x['left'] for x in export.export('claude',raw,now)['windows']],[94,100])
 def test_invalid(self):
  for n,t in [(True,now+1),(-1,now+100),(101,now+1),(42,now),(42,None),(float('nan'),now+2)]:
   with self.assertRaises(ValueError):export.export('claude',{'rate_limits':{'five_hour':{'used_percentage':n,'resets_at':t}}},now)
 def test_wrong_pool(self):
  with self.assertRaises(ValueError):export.export('codex',{'rateLimits':{'limitId':'other','primary':{'windowDurationMins':300,'usedPercent':0,'resetsAt':now+30}}},now)
 def test_file(self):
  with tempfile.TemporaryDirectory() as tmp:
   f=pathlib.Path(tmp)/'claude.json'
   with patch.object(sys,'argv',['export.py','claude',str(f)]),contextlib.redirect_stdout(io.StringIO()):
    for used in (10,20):
     msg={'private':'must-not-save','rate_limits':{'five_hour':{'used_percentage':used,'resets_at':int(time.time())+2000}}}
     with patch.object(sys,'stdin',io.StringIO(json.dumps(msg))):export.main()
     self.assertNotIn('must-not-save',f.read_text());self.assertEqual(json.loads(f.read_text())['windows'][0]['left'],100-used)
    with patch.object(sys,'stdin',io.StringIO('{}')),self.assertRaises(ValueError):export.main()
    self.assertEqual(json.loads(f.read_text())['windows'][0]['left'],80)
 def test_rpc(self):
  class Proc:
   stdin=io.StringIO();stdout=io.StringIO('{"id":1,"result":{}}\n{"method":"event"}\n{"id":2,"result":{"ok":true}}\n')
   def terminate(self):pass
   def wait(self,t):pass
  with patch.object(export.subprocess,'Popen',return_value=Proc()):self.assertTrue(export.collect()['ok'])
  self.assertEqual([json.loads(l)['method'] for l in Proc.stdin.getvalue().splitlines()],['initialize','initialized','account/rateLimits/read'])
if __name__=='__main__':unittest.main()
