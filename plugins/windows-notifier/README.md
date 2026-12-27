# Claude Code Windows Notifier

适用于 Windows 原生 Claude Code，使用已经安装的 BurntToast。
不安装依赖、不访问网络、不读取会话记录、不主动修改 Claude Code 配置。

## 事件

| Hook | 行为 |
| --- | --- |
| Stop | 提醒主 agent 本轮回复已结束。 |
| StopFailure | 提醒 API 异常停止，显示错误类型与可用的简短错误详情。 |
| Notification | 显示所有通知类型、原始标题与消息（如果提供）。 |

三个事件都省略 matcher 和 if，不按类型过滤，不去重。通知中附加当前工作目录的
末级名称（如存在）。标题为中文，原始错误/消息保留原语言，过长文本截断。

## 安装

将 ZIP 解压到一个长期保留的位置。在 PowerShell 中进入解压得到的
`claude-windows-notifier` 目录（包含 `.claude-plugin/marketplace.json`）。

### 方式一：单次加载测试

```powershell
$plugin = (Resolve-Path ".\plugins\windows-notifier").Path
claude --plugin-dir "$plugin"
```

进入 Claude Code 后执行 `/hooks`，确认三个事件已注册。
发送一个简单问题测试 Stop。注意：退出后此方式不会自动加载插件。

### 方式二：全局安装（推荐）

在同一个解压目录的 PowerShell 中执行：

```powershell
claude plugin marketplace add "$((Get-Location).Path)"
claude plugin install windows-notifier@windows-notifier-local --scope user
claude plugin list
```

重启 Claude Code 或在会话内执行 `/reload-plugins`，再使用 `/hooks` 验证。
保留解压目录供本地 Marketplace 使用。全局安装后无需再使用 --plugin-dir，
也不要同时保留旧的同类 settings.json Hooks，否则可能出现重复提醒。

### 停用 / 卸载

```powershell
claude plugin disable windows-notifier@windows-notifier-local --scope user
# 或完全卸载
claude plugin uninstall windows-notifier@windows-notifier-local --scope user
claude plugin marketplace remove windows-notifier-local
```

## 独立测试（不会触发真实 API 错误）

从解压目录在 PowerShell 运行：

```powershell
$script = (Resolve-Path ".\plugins\windows-notifier\scripts\notify.ps1").Path
foreach ($event in @("Stop", "StopFailure", "Notification")) {
    powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$script" -TestEvent $event
    Start-Sleep -Seconds 2
}
```

这会分别尝试发送三条本地 Toast。若只想查看转换后的内容，不弹通知：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$script" -TestEvent StopFailure -DryRun
```

## 实现与排查

- Hook 通过 Claude Code 的 exec form（command + args）调用 Windows PowerShell，
  插件路径由 `${CLAUDE_PLUGIN_ROOT}` 解析，不需要写死用户名或安装位置。
- 优先使用 Windows PowerShell 5.1；如果 BurntToast 无法导入，且 PATH 中有
  `pwsh.exe`，尝试使用 PowerShell 7。请确保至少一个宿主能加载该模块。
- ExecutionPolicy Bypass 只作用于该子进程，不改变系统或用户执行策略；
  组织强制策略仍然可能阻止脚本运行。
- Hook 同步执行，20 秒超时，不返回阻塞/继续决策；发送失败返回非阻塞错误码 1。
  正常发送不输出任何内容。
- 如果无通知，先做独立测试；检查 BurntToast 模块可用性、Windows 通知权限、
  勿扰模式、桌面登录状态、Claude Code 版本与工作区信任。
- 如果 Claude Code 版本不识别 StopFailure 或 command + args，请升级 Claude Code。
  可使用 `claude --version`、`claude update`、`claude --debug` 排查。
- Notification 不过滤 idle_prompt 等事件，因此可能在 Stop 之后再次提醒；
  Claude Code 自带通知或其他插件也可能产生重复提醒。
- 这些通知可能在 Windows 通知中心或锁屏显示，包括项目名及错误/通知消息；
  若涉及敏感内容，请调整 Windows 的锁屏通知隐私设置。
- Stop 表示本轮回复结束，不保证所有后台任务已完成。StopFailure 只在 Claude
  Code 真正发出该事件时执行，网络仍在自动重试、卡死、崩溃、强制杀进程均不保证
  通知。此插件刻意未加入 Interrupt、SessionEnd 或额外进程监控。

## 官方参考

- https://code.claude.com/docs/en/hooks
- https://code.claude.com/docs/en/plugins-reference
- https://code.claude.com/docs/en/plugin-marketplaces
- https://github.com/Windos/BurntToast
