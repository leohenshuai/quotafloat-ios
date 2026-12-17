# 订阅额度核验｜2026-12-17 UTC

未找到任意第三方可申请的个人订阅余量只读 OAuth scope、通用 REST API 或实时窗口 CSV/JSON 下载。**无需复制客户端 ID、手搬令牌的自动化有条件可行**：Codex 官方进程可主动读，Claude Code 可被动输出；都不是免登录或独立云端查询。

- **入口**：`/tmp/quota-ref.swift:935` 建议改用 [Codex 用量](https://chatgpt.com/codex/settings/usage)（[定价文档](https://developers.openai.com/codex/pricing)）；第三方应用限额管理用 [ChatGPT 用量](https://chatgpt.com/settings/usage)（[官方指引](https://developers.openai.com/siwc/ui-ux-guidelines)）。937 行 [Claude 个人用量](https://claude.ai/settings/usage) 保留；[组织用量](https://claude.ai/admin-settings/usage) 需权限（[文档](https://code.claude.com/docs/en/costs)）。[工作区分析导出](https://developers.openai.com/codex/enterprise/workspace-analytics)不等于个人实时余量。
- **Codex**：[官方 app-server](https://developers.openai.com/codex/app-server) 明确允许既有本地或开源应用继续使用其认证，禁止商业或托管服务使用该认证。适用时用户本人在官方 Codex 登录，本地 stdio 初始化后调用 `account/rateLimits/read` 并监听 `account/rateLimits/updated`，读 `rateLimitsByLimitId`（兼容 `rateLimits`）的 `usedPercent/windowDurationMins/resetsAt`。只读的是方法，不是整个进程权限；不暴露远程 RPC。
- **新应用**：[Sign in with ChatGPT](https://developers.openai.com/siwc/llms-full.txt) 支持符合条件的开源、本地个人项目动态注册、浏览器授权及 PKCE；商业或远程托管先[申请](https://openai.com/form/sign-in-with-chatgpt-interest/)。`chatgpt.tokens.use.direct` 是推理授权，不是读额度；官方明确不可指向 `backend-api`，也未保证此授权可读上述 RPC。429 可能只是单应用限额。
- **Claude**：[政策](https://code.claude.com/docs/en/legal-and-compliance) 禁第三方自设 Claude.ai 登录、收存或中转会话凭据；用户可自行登录未修改的官方 Claude Code。[状态栏 JSON](https://code.claude.com/docs/en/statusline) 在 Pro/Max/Ultra 会话首次 API 响应后可输出 `rate_limits.{five_hour,seven_day}.{used_percentage,resets_at}`。用户选择启用后仅提取这些字段；缺失、过期标未知，不发探测请求。[`/usage` 查看，`/export` 只导出对话](https://code.claude.com/docs/en/commands)。

建议停用参考代码 653、1007 行所述 `/api/oauth/usage`、`/backend-api/wham/usage` 主动轮询，不把内部响应头当公开契约。普通移动端默认跳官方页；符合条件的本地集成只传窗口快照与采集时间。仅核对公开文档和参考代码，未访问账号或凭据、未编译或改工程。
