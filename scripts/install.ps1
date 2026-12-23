# BitSrunLoginGo - Windows auto-start manager (Windows PowerShell 5.1)
# From the repo root, run .\scripts\install.ps1 <action> as Administrator.
param(
    [ValidateSet("install", "uninstall", "status", "start", "stop", "restart")]
    [string]$Action = "install",
    [switch]$Elevate,
    [switch]$PauseOnExit
)

$ErrorActionPreference = "Stop"
$TaskName = "BitSrunLogin"
$WorkDir = Split-Path -Parent $PSScriptRoot
$ExePath = Join-Path $WorkDir "bitsrun.exe"
$ConfigPath = Join-Path $WorkDir "Config.yaml"
$ExtraArgs = "--auto-acid --auto-enc"

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-PreCheck {
    $hasExe = Test-Path -LiteralPath $ExePath -PathType Leaf
    if (-not $hasExe) {
        Write-Host "[ERROR] Missing bitsrun.exe. Download the Windows release from:" -ForegroundColor Red
        Write-Host "        https://github.com/Mmx233/BitSrunLoginGo/releases"
        Write-Host "        Place bitsrun.exe in the repository root: $WorkDir"
    }

    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        Write-Warning "Config.yaml missing. Copy Config.example.yaml to Config.yaml and fill in username and password."
        Write-Host "          First run can also generate Config.yaml. Edit it, then run .\scripts\install.ps1 restart."
    } elseif ((Get-Item -LiteralPath $ConfigPath).Length -eq 0) {
        Write-Warning "Config.yaml is empty. Fill in your account details before starting."
    }
    if (-not $hasExe) { throw "Cannot install without bitsrun.exe." }
}

function Get-LoginTask {
    # Avoid changing a task installed from another directory.
    $task = Get-ScheduledTask -TaskPath "\" -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($task -and ($task.Actions.Count -ne 1 -or $task.Actions[0].Execute -ne $ExePath)) {
        throw "Task '$TaskName' points elsewhere. Check the original installation first."
    }
    return $task
}

function Get-LoginFirewallRule {
    # Older installs used a generated rule ID. Match the program as well as the display name.
    Get-NetFirewallRule -DisplayName $TaskName -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Direction -eq "Outbound" -and $_.Action -eq "Allow" -and
                ($_ | Get-NetFirewallApplicationFilter).Program -eq $ExePath
        }
}

function Show-LoginStatus {
    $task = Get-LoginTask
    if (-not $task) {
        Write-Host "[INFO] Task '$TaskName' is not installed or cannot be read."
        Write-Host "       Run .\scripts\install.ps1 install or double-click scripts\install.bat."
        return
    }
    $info = Get-ScheduledTaskInfo -InputObject $task
    Write-Host "Task         : $TaskName"
    Write-Host "State        : $($task.State)"
    Write-Host "Enabled      : $($task.Settings.Enabled)"
    Write-Host "Last run     : $($info.LastRunTime)"
    Write-Host "Last result  : $($info.LastTaskResult)"
    Write-Host "Program      : $ExePath"
    Write-Host "Task state does not confirm campus network login."
}

function Start-LoginTask {
    Start-ScheduledTask -TaskPath "\" -TaskName $TaskName
    Write-Host "[OK] Start requested for '$TaskName'." -ForegroundColor Green
    Start-Sleep -Seconds 2
    Show-LoginStatus
}

function Stop-LoginTask {
    $task = Get-LoginTask
    if (-not $task) { throw "Task '$TaskName' is unavailable." }
    if ($task.State -notin @("Running", "Queued")) { return }
    Stop-ScheduledTask -TaskPath "\" -TaskName $TaskName
    # IgnoreNew would discard an immediate restart while the old instance is stopping.
    for ($i = 0; $i -lt 40; $i++) {
        $task = Get-LoginTask
        if ($task -and $task.State -notin @("Running", "Queued")) {
            Write-Host "[OK] Task stopped." -ForegroundColor Green
            return
        }
        Start-Sleep -Milliseconds 250
    }
    throw "Could not confirm task stop within 10 seconds. Check status before retrying."
}

function Invoke-Install {
    Invoke-PreCheck
    $existing = Get-LoginTask
    Write-Host "Installing $TaskName at system startup as SYSTEM"
    Write-Host "Program      : $ExePath"
    Write-Host "Working dir  : $WorkDir"
    Write-Host "Arguments    : $ExtraArgs"

    $actionParams = @{
        Execute = $ExePath
        WorkingDirectory = $WorkDir
    }
    if (-not [string]::IsNullOrWhiteSpace($ExtraArgs)) {
        $actionParams.Argument = $ExtraArgs
    }

    $taskParams = @{
        TaskName = $TaskName
        TaskPath = "\"
        Description = "Srun campus network auto-login daemon"
        Action = New-ScheduledTaskAction @actionParams
        Trigger = New-ScheduledTaskTrigger -AtStartup
        Principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
        Settings = New-ScheduledTaskSettingsSet `
            -StartWhenAvailable `
            -RestartInterval (New-TimeSpan -Minutes 1) `
            -RestartCount 3 `
            -ExecutionTimeLimit (New-TimeSpan -Days 365) `
            -MultipleInstances IgnoreNew `
            -Compatibility Win8
    }
    if ($existing) { Stop-LoginTask }
    Register-ScheduledTask @taskParams -Force | Out-Null
    Write-Host "[OK] Scheduled task registered." -ForegroundColor Green

    try {
        if (-not (Get-LoginFirewallRule)) {
            New-NetFirewallRule -DisplayName $TaskName -Direction Outbound `
                -Program $ExePath -Action Allow -Profile Any `
                -Description "Allow BitSrunLogin outbound traffic" | Out-Null
            Write-Host "[OK] Firewall outbound rule added." -ForegroundColor Green
        }
    } catch {
        Write-Warning "Could not configure the outbound firewall rule: $_"
    }
    Start-LoginTask
}

function Invoke-Uninstall {
    $task = Get-LoginTask
    if ($task) {
        Stop-LoginTask
        Unregister-ScheduledTask -InputObject $task -Confirm:$false
        Write-Host "[OK] Scheduled task removed." -ForegroundColor Green
    } else {
        Write-Host "[INFO] No matching scheduled task found."
    }
    $rules = Get-LoginFirewallRule
    if ($rules) {
        $rules | Remove-NetFirewallRule
        Write-Host "[OK] Firewall outbound rule removed." -ForegroundColor Green
    }
    Write-Host "Local files, including Config.yaml, were left in place."
}

# The wrappers request elevation once. Pass the path as data to -File, never as code.
$exitCode = 0
try {
    if (-not (Test-Admin)) {
        if (-not $Elevate) { throw "Run PowerShell as Administrator or use the .bat shortcuts." }
        Write-Host "Requesting administrator privileges..."
        $commandLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" {1} -PauseOnExit' -f $PSCommandPath, $Action
        $child = Start-Process -FilePath (Join-Path $PSHOME "powershell.exe") `
            -ArgumentList $commandLine -Verb RunAs -Wait -PassThru
        $PauseOnExit = $false
        $exitCode = $child.ExitCode
    } else {
        if ($Action -eq "start" -and -not (Get-LoginTask)) {
            throw "Task '$TaskName' is unavailable. Run .\scripts\install.ps1 install first."
        }
        switch ($Action) {
            "install"   { Invoke-Install }
            "uninstall" { Invoke-Uninstall }
            "status"    { Show-LoginStatus }
            "start"     { Start-LoginTask }
            "stop"      { Stop-LoginTask }
            "restart"   { Stop-LoginTask; Start-LoginTask }
        }
    }
} catch {
    Write-Host "[ERROR] $_" -ForegroundColor Red
    $exitCode = 1
}
if ($PauseOnExit) { [void](Read-Host "Press Enter to exit") }
exit $exitCode
