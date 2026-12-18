import unittest,plistlib,itertools,subprocess
from pathlib import Path
D=Path(__file__).resolve().parent
class Service(unittest.TestCase):
 def test_scope(self):
  p=plistlib.loads((D/'Package/worker.plist').read_bytes())
  self.assertEqual(p['UserName'],'mobile');self.assertEqual(p['ProgramArguments'],['/var/jb/Applications/QuotaOne.app/Minis','--quota-worker']);self.assertNotIn('KeepAlive',p);self.assertGreaterEqual(p['StartInterval'],300)
 def test_scripts(self):
  for f in ['postinst','prerm']:
   s=(D/'Package'/f).read_text();subprocess.run(['sh','-n'],input=s,text=True,check=True);self.assertNotIn('killall',s)
 def test_no_secrets_in_job(self):
  s=(D/'Worker.swift').read_text();job=s.split('private struct OneJob:')[1].split('private enum OneIPC')[0]
  for name in ['apiKey','accessToken','refreshToken','credential','password']:self.assertNotIn(name,job)
  self.assertIn('completionHandler(nil)',s);self.assertIn('OneIPC.plan?.epoch==plan.epoch',s)
 def test_no_ui_or_db_in_worker(self):
  s=(D/'Worker.swift').read_text().split('private final class OneWorker')[1]
  for name in ['QuotaStore.shared','ProviderConfigStore.shared','UIApplication.shared','refreshToken','saveOAuthToken']:self.assertNotIn(name,s)
 def test_age_model(self):
  for now,age,enabled in itertools.product((100,4194304,4194400),(0,14,15,16,59,60,61),(False,True)):
   stamp=(now-age)&0x3fffff
   actual=(now-stamp)&0x3fffff
   self.assertEqual(actual,age);self.assertEqual(actual<(60 if enabled else 15),age<15 or enabled and age<60)
 def test_eligibility_model(self):
  for enabled,front,waiting,locked,age in itertools.product((False,True), (False,True),(False,True),(False,True),(0,4,5,9,10,14,15,30)):
   due=enabled and not front and not waiting and age>=(15 if locked else 10)
   if not enabled or front or waiting or age<10 or (locked and age<15):self.assertFalse(due)
   elif age>=15:self.assertTrue(due)
if __name__=='__main__':unittest.main()
