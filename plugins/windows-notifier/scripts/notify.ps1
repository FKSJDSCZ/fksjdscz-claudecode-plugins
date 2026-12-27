# Windows-only Claude Code hook. Input is UTF-8 JSON on stdin.
# No network requests, installation, configuration writes, or transcript reads.
# Exit 1 is a non-blocking hook error; never use exit 2.
[CmdletBinding()]
param(
    [ValidateSet('Stop', 'StopFailure', 'Notification')]
    [string]$TestEvent,
    [switch]$DryRun,
    [string]$PreparedToastBase64
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'

function Limit-Text {
    param([AllowNull()][object]$Value, [int]$Length = 220)
    if ($null -eq $Value) { return '' }
    $s = ([string]$Value -replace '[\x00-\x1F\x7F]', ' ' -replace '\s+', ' ').Trim()
    if ($s.Length -gt $Length) {
        $s = $s.Substring(0, $Length - 1)
        if ([char]::IsHighSurrogate($s[$s.Length - 1])) {
            $s = $s.Substring(0, $s.Length - 1)
        }
        $s += '…'
    }
    return $s
}

function New-ToastData {
    param($EventData)
    $project = Limit-Text $EventData.cwd 200
    if ($project) {
        $project = ($project -replace '[\\/]+$', '') -split '[\\/]'
        $project = Limit-Text ($project[-1]) 50
    }

    switch ($EventData.hook_event_name) {
        'Stop' {
            $title = 'Claude Code | 任务完成'
            $body = '本轮回复已结束，请查看结果。'
        }
        'StopFailure' {
            $title = 'Claude Code | 异常停止'
            $kind = Limit-Text $EventData.error 60
            if (-not $kind) { $kind = 'unknown' }
            $detail = Limit-Text $EventData.error_details 170
            if (-not $detail) {
                $detail = Limit-Text $EventData.last_assistant_message 170
            }
            $body = "错误类型：$kind"
            if ($detail) { $body += " | $detail" }
        }
        'Notification' {
            $title = 'Claude Code | 通知'
            $kind = Limit-Text $EventData.notification_type 60
            if (-not $kind) { $kind = 'unknown' }
            $originalTitle = Limit-Text $EventData.title 70
            $message = Limit-Text $EventData.message 180
            $body = "[$kind]"
            if ($originalTitle) { $body += " $originalTitle" }
            if ($message) { $body += " $message" }
            if (-not $originalTitle -and -not $message) {
                $body += ' 请查看 Claude Code。'
            }
        }
        default { throw 'Unsupported or missing hook_event_name.' }
    }

    if ($project) { $body = "[$project] $body" }
    return [pscustomobject]@{
        Title = (Limit-Text $title 70)
        Body  = (Limit-Text $body 260)
    }
}

try {
    if ($PreparedToastBase64) {
        # Internal fallback from Windows PowerShell to PowerShell 7.
        # Pass only the short display data, not the original hook payload.
        $decoded = [Text.Encoding]::UTF8.GetString(
            [Convert]::FromBase64String($PreparedToastBase64)
        )
        $toast = ConvertFrom-Json -InputObject $decoded
    }
    else {
        if ($TestEvent) {
            $eventData = [pscustomobject]@{
                hook_event_name = $TestEvent
                cwd = 'C:\Projects\demo'
                error = 'rate_limit'
                error_details = '429 Too Many Requests (test)'
                notification_type = 'permission_prompt'
                title = '测试通知'
                message = 'Claude Code 需要你的授权（测试）。'
            }
        }
        else {
            $reader = [IO.StreamReader]::new(
                [Console]::OpenStandardInput(), [Text.Encoding]::UTF8
            )
            try { $raw = $reader.ReadToEnd() }
            finally { $reader.Dispose() }
            if ([string]::IsNullOrWhiteSpace($raw)) {
                throw 'No hook JSON received on stdin.'
            }
            $eventData = ConvertFrom-Json -InputObject $raw
        }
        $toast = New-ToastData $eventData
    }

    if ($DryRun) {
        $toast | ConvertTo-Json -Compress
        exit 0
    }

    try {
        Import-Module BurntToast -ErrorAction Stop *> $null
        if (-not (Get-Command New-BurntToastNotification -ErrorAction SilentlyContinue)) {
            throw 'BurntToast notification command is unavailable.'
        }
    }
    catch {
        # BurntToast may have been installed in PowerShell 7's module path only.
        $pwsh = $null
        if ($PSVersionTable.PSEdition -eq 'Desktop' -and -not $PreparedToastBase64) {
            $pwsh = Get-Command pwsh.exe -CommandType Application -ErrorAction SilentlyContinue |
                Select-Object -First 1
        }
        if ($null -ne $pwsh) {
            $encoded = [Convert]::ToBase64String(
                [Text.Encoding]::UTF8.GetBytes(($toast | ConvertTo-Json -Compress))
            )
            & $pwsh.Source -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass `
                -File $PSCommandPath -PreparedToastBase64 $encoded
            exit $LASTEXITCODE
        }
        throw
    }

    # Use the minimal common BurntToast interface, without version-specific AppId.
    New-BurntToastNotification -Text @([string]$toast.Title, [string]$toast.Body) `
        -ErrorAction Stop *> $null
    exit 0
}
catch {
    [Console]::Error.WriteLine(('windows-notifier: ' + $_.Exception.Message))
    exit 1
}
