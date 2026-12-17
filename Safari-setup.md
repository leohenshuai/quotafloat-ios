# 余量窗 · Safari 登录测试版

Google 登录不再走 App 内嵌浏览器。在 Safari 的 ChatGPT 官网登录；扩展只在 https://chatgpt.com/settings/usage 页面加载。不会拿走 Cookie、令牌或登录输入。浏览器授权以网站为单位。数据源是当前 Safari 账号，不核对本人身份，切换账号须先停止同步。

## 安装条件
需同时签主程序与 PlugIns/QuotaReader.appex，不可删除插件。两个 provisioning profile 均须允许相同的 App Group `group.com.leohenshuai.quotafloat`。签名若改组名要同步修改两处 entitlements 与 SharedQuota/SafariBridge.swift 中常量，普通免费自签可能不支持。原 IPA 签名工具若删除扩展或去掉此权限，不能使用此同步。

1. 设置 → App → Safari → 扩展 → 余量窗读取器，启用并允许 chatgpt.com。
2. 余量窗 → Codex 账号 → 启用同步并打开官网。iOS 使用默认浏览器打开链接，若不是 Safari，请把链接复制到 Safari。
3. 用 Google 登录，若回到首页，重新打开用量页或在 Safari 里刷新。看到同步提示后返回余量窗。首次只允许绑定一个 Safari 账号。
4. 只要官网页面加载到明确的剩余百分比，扩展就自动发出数值。可选每十分钟重新加载前台可见的用量页；切换到其他程序不会在后台自动访问网站。超过 30 分钟或到达重置时间后不再展示过期窗口。停止同步不等于退出 Safari 的 Google 账号。

验证边界：Minis WebKit 登录态下的实际网页解析已验证；后台通信使用模拟消息测试。尚未验证 Xcode 编译、Apple 签名权限、Safari 中的全新 Google 登录与扩展原生消息、画中画。不是已经验证成功的完整登录方案。
