#!/usr/bin/env python3
"""Prepare a fresh rootless staging tree. Does not install or restart any services."""
from pathlib import Path
import plistlib,shutil,subprocess,sys
from prepare import HERE,BUNDLE,REV
PKG='com.leohenshuai.quotaone'

def mach(p):
    with p.open('rb') as stream:return stream.read(4) in (b'\xcf\xfa\xed\xfe',b'\xca\xfe\xba\xbe',b'\xca\xfe\xba\xbf')

def layout(app,plugin,root,fixture=False):
    assert not root.exists(), 'staging path must not exist'
    info=plistlib.loads((app/'Info.plist').read_bytes());assert info['CFBundleIdentifier']==BUNDLE
    assert info['CFBundleDisplayName']=='余量窗' and 'CFBundleURLTypes' not in info
    assert info['CFBundleExecutable']=='Minis'
    assert not (app/'PlugIns').exists() and not (app/'Extensions').exists()
    assert all(not p.is_symlink() for p in app.rglob('*'))
    if not fixture:
        assert mach(plugin) and mach(app/'Minis')
        subprocess.run(['lipo',str(plugin),'-verify_arch','arm64','arm64e'],check=True)
        for p in [plugin,app]:subprocess.run(['codesign','--verify','--strict',str(p)],check=True)
    target=root/'var/jb'; dest=target/'Applications/QuotaOne.app'
    shutil.copytree(app,dest)
    lib=target/'Library/MobileSubstrate/DynamicLibraries';lib.mkdir(parents=True)
    shutil.copy2(plugin,lib/'QuotaHUD.dylib');shutil.copy2(HERE/'HUD/QuotaHUD.plist',lib/'QuotaHUD.plist')
    doc=target/'usr/share/doc'/PKG;doc.mkdir(parents=True)
    shutil.copyfile(HERE/'HUD/LICENSE',doc/'copyright');shutil.copyfile(HERE/'README.md',doc/'README.md')
    job=target/'Library/LaunchDaemons/com.leohenshuai.quotaone.worker.plist'
    job.parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(HERE/'Package/worker.plist',job);job.chmod(0o644)
    settings=plistlib.loads(job.read_bytes())
    assert settings['UserName']=='mobile' and settings['ProgramArguments']==['/var/jb/Applications/QuotaOne.app/Minis','--quota-worker']
    ctrl=root/'DEBIAN';ctrl.mkdir()
    for f in ('control','postinst','prerm'):
        shutil.copyfile(HERE/'Package'/f,ctrl/f);(ctrl/f).chmod(0o644 if f=='control' else 0o755)
    (dest/'Minis').chmod(0o755);(lib/'QuotaHUD.dylib').chmod(0o755)
    assert len(list(root.rglob('*.app')))==1
    assert plistlib.loads((lib/'QuotaHUD.plist').read_bytes())=={'Filter':{'Executables':['SpringBoard']}}
    print('one app, one SpringBoard filter, one dpkg identity')
if __name__=='__main__': layout(*(Path(p).resolve() for p in sys.argv[1:]))
