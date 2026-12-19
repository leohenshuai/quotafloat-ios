"""Model tests for local provider catalog reconciliation; not device Keychain tests."""
import itertools, unittest
from pathlib import Path

def merge(primary,seed,backup,deleted):
    out={}
    for source in (primary,seed,backup):
        for key,value in source:
            if key not in deleted:out.setdefault(key,value)
    return out

class CatalogRecovery(unittest.TestCase):
    def test_all_combinations(self):
        for masks in itertools.product(range(8),repeat=4):
            p,s,b,d=({i for i in range(3) if m>>i&1} for m in masks)
            inputs=[[(i,tag) for i in ids] for ids,tag in zip((p,s,b),('db','json','backup'))]
            got=merge(*inputs,d)
            self.assertEqual(set(got),(p|s|b)-d)
            for i in got:self.assertEqual(got[i],'db' if i in p else 'json' if i in s else 'backup')
    def test_empty_database_and_backup_only(self):
        got=merge([],[],[('existing-account-id','metadata')],set())
        self.assertEqual(got,{'existing-account-id':'metadata'})
        self.assertEqual(merge([],list(got.items()),list(got.items()),set()),got)
    def test_partial_database(self):
        self.assertEqual(merge([('a',1)],[('b',2)],[('c',3)],set()),{'a':1,'b':2,'c':3})
    def test_deleted_does_not_return(self):
        self.assertEqual(merge([('a',1)],[('a',1)],[('a',1)],{'a'}),{})
    def test_source_wiring(self):
        d=Path(__file__).resolve().parent
        p=(d/'provider-retention.patch').read_text();s=(d/'DirectoryBackup.swift').read_text()
        self.assertEqual(p.count('defer { oneFinishLoad(seed:seed) }'),2)
        self.assertIn('var deleted:[ProviderConfigTombstone]? = nil',s)
        self.assertIn('guard loadDegradation == .none',s)
        self.assertIn('disk.degradation == .none && disk.config != config { save() }',s)
        self.assertIn('oneBackup(config)\n        oneReady=true',s)
        self.assertNotIn('UUID()',s)
if __name__=='__main__':unittest.main()
