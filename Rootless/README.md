# 余量窗 One · 单 DEB 实验版

面向 iOS 16、Dopamine rootless 与 ElleKit。使用 OpenMinis 91901db77349579890c2449d607a19e93caf5274 的原生账号设置与 QuotaStore。GPLv3，随包附许可；上游 https://github.com/OpenMinis/OpenMinis ，改动在本目录。Home.swift 替换启动入口，原聊天、终端入口不启动，但没有删除原工程所有代码与依赖，包仍可能较大。不会访问原 Minis 或 Safari 的账号数据。新应用要独立授权，不保证独立签名后 OAuth 有效。

一次安装只用 Sileo 打开一个 DEB。无需另装 IPA、Safari 扩展或同步脚本。重载桌面后打开「余量窗」→ 添加与管理账号 → 登录 ChatGPT → 返回首页 → 点账号 → 打开全局余量悬浮窗。首版桌面只显示主 Codex 订阅的五小时及每周窗口，未返回的窗口不显示。按住拖动、轻点折叠、长按关闭。设置支持尺寸、透明度、颜色、预警阈值、轮播和检查刷新间隔。数据来自原生额度缓存，后台暂停时不会强行保活，观察时间超过 15 分钟即隐藏。未使用画中画。Darwin 通知在本机传递数值和时间，非私密通道；不传令牌或身份，不应作为计费依据。

组件：`/var/jb/Applications/QuotaOne.app`、`/var/jb/Library/MobileSubstrate/DynamicLibraries/QuotaHUD.{dylib,plist}`。插件只加载到 SpringBoard。仅注册本包图标，不自动重启、不清空其他 App。卸载时在 Sileo 移除余量窗 One 并重载桌面。卸载前主动在应用内移除账号，Keychain 数据不保证自动清除。出现 SpringBoard 异常时停用插件注入并移除本包，不要反复重载。未经真机验证前不应作为稳定版。

构建配置：`.github/workflows/quota-one.yml` 手动运行。需真实验证 rootless 应用容器、钥匙串、OAuth 回调、Darwin 通知、SpringBoard 场景和触摸穿透、锁屏和录屏隐藏。没有验证以上环节前，不能以静态测试代替安装验收。
