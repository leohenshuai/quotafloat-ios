#!/usr/bin/env python3
"""Apply only to an isolated checkout of pinned OpenMinis."""
from pathlib import Path
import json,plistlib,re,shutil,subprocess,sys
HERE=Path(__file__).resolve().parent
REV='91901db77349579890c2449d607a19e93caf5274'
BUNDLE='com.leohenshuai.quotaone'

def stage(root,fixture=False):
    ios=root/'src/ios'
    if not fixture:
        assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=root,text=True).strip()==REV
        assert not subprocess.check_output(['git','status','--porcelain','--untracked-files=no'],cwd=root)
    # Xcode 26 cannot type-check iOS 27-only toolbar/fold APIs, even under #available.
    # Preserve upstream's pre-27 behavior on the supported iOS 16 device.
    if not fixture:
        subprocess.run(['git','apply','--check',HERE/'sdk26.patch'],cwd=root,check=True)
        subprocess.run(['git','apply',HERE/'sdk26.patch'],cwd=root,check=True)
    if (ios/'Providers/Quota/QuotaAdapters.swift').is_file() or not fixture:
        subprocess.run(['git','apply',HERE/'zhipu.patch'],cwd=root,check=True)
    patch=HERE/'HUD/global.patch'
    subprocess.run(['git','apply','--check',patch],cwd=root,check=True)
    subprocess.run(['git','apply',patch],cwd=root,check=True)
    main=ios/'MinisApp.swift'; source=main.read_text()
    marker='@main\nstruct MinisApp: App'
    assert source.count(marker)==1
    main.write_text(source.replace(marker,'// Quota One, 2026-12-17: original scene retained but not launched.\nstruct MinisApp: App'))
    picker=ios/'Views/Providers/ProviderInstancesView.swift'
    if picker.is_file() or not fixture:
        original=picker.read_text()
        start=original.index('        .fileImporter(isPresented: $showImportFile')
        end=original.index('        // [T-provider-group-swipe-actions]',start)
        picker.write_text(original[:start]+"""        .modifier(OneProviderImport(config:store,picking:$showImportFile))
"""+original[end:])
    provider=ios/'Providers/ProviderConfigStore.swift'
    if provider.is_file() or not fixture:
        subprocess.run(['git','apply',HERE/'provider-retention.patch'],cwd=root,check=True)
        text=provider.read_text()
        wake='        Task { @MainActor in ProviderConfigStore.shared.authRevision &+= 1 }'
        assert text.count(wake)==1
        text=text.replace(wake,'        if CommandLine.arguments.contains("--quota-worker") { return }\n'+wake)
        provider.write_text(text+'\n'+(HERE/'DirectoryBackup.swift').read_text())
    sheet=ios/'Views/Providers/QuotaDetailSheet.swift'
    assert 'GlobalQuotaPublisher' in sheet.read_text() and 'MinisQuotaRenderer' not in sheet.read_text()
    sheet.write_text(sheet.read_text()+'\n'+(HERE/'Home.swift').read_text()+'\n'+(HERE/'ProviderTools.swift').read_text()+'\n'+(HERE/'Worker.swift').read_text()+'\n'+(HERE/'OneCopyPicker.swift').read_text())
    header=ios/'MinisApp-Bridging-Header.h'
    assert header.is_file();header.write_text(header.read_text()+'\n#import <notify.h>\n')
    for path in ios.rglob('*'):
        if path.is_symlink() or path.suffix not in {'.swift','.pbxproj','.entitlements','.plist','.m','.h','.xcconfig'}:continue
        if not path.is_file() or not path.resolve().is_relative_to(ios.resolve()):continue
        data=path.read_bytes(); changed=data.replace(b'com.openminis.app',BUNDLE.encode())
        if data!=changed:path.write_bytes(changed)
    launch=ios/'Launch Screen.storyboard'
    if launch.is_file() or not fixture:
        assert launch.is_file();shutil.copyfile(HERE/'LaunchScreen.storyboard',launch)
    info=ios/'Info.plist'; pl=plistlib.loads(info.read_bytes())
    pl['CFBundleDisplayName']='余量窗';pl['CFBundleName']='QuotaOne'
    for k in ('CFBundleURLTypes','CFBundleDocumentTypes','UTExportedTypeDeclarations','UTImportedTypeDeclarations','UIApplicationShortcutItems','UIBackgroundModes','BGTaskSchedulerPermittedIdentifiers'):
        pl.pop(k,None)
    info.write_bytes(plistlib.dumps(pl))
    for path in ios.glob('*.lproj/InfoPlist.strings'):
        text=path.read_text();path.write_text(re.sub(r'("?CFBundle(?:Display)?Name"?\s*=\s*)"[^"]*";',r'\1"余量窗";',text))
    icons=ios/'Assets.xcassets/AppIcon.appiconset';src=HERE.parent/'Sources/Assets.xcassets/AppIcon.appiconset/Icon-1024@1x.png'
    for row in json.loads((icons/'Contents.json').read_text())['images']:
        if row.get('filename') and row.get('size')=='1024x1024':
            dest=icons/row['filename'];assert dest.resolve().parent==icons.resolve();shutil.copyfile(src,dest)
    conf=ios/'Configs/ProviderCustomization.xcconfig'
    shutil.copyfile(str(conf)+'.example',conf)
    assert ('PRODUCT_BUNDLE_IDENTIFIER = '+BUNDLE+';') in (ios/'Minis.xcodeproj/project.pbxproj').read_text()
    print('Independent entry, app ID, quota patch and icon applied')
if __name__=='__main__':stage(Path(sys.argv[1]).resolve())
