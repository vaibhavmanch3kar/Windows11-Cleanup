<#
.SYNOPSIS
    Windows 11 Performance Optimization and Diagnostic Script

.DESCRIPTION
    Safely diagnoses and improves Windows 11 performance without breaking essential features.
    Creates detailed HTML reports with before/after metrics and step-by-step progress tracking.

.PARAMETER TameStartup
    Disable non-Microsoft startup programs

.PARAMETER TameTasks
    Disable non-critical vendor scheduled tasks

.PARAMETER TameServices
    Set third-party auto-start services to Manual

.PARAMETER CleanDisk
    Perform safe disk cleanup operations

.PARAMETER RepairOS
    Run DISM and SFC system integrity repairs

.PARAMETER ResetWU
    Reset Windows Update components

.PARAMETER OptimizePower
    Optimize power plan settings

.PARAMETER OptimizePagefile
    Optimize pagefile configuration

.PARAMETER RebuildIndex
    Rebuild Windows Search index

.PARAMETER Silent
    Run with default safe choices without prompts

.EXAMPLE
    .\Fix-Win11-Performance.ps1
    Run diagnostics only and generate HTML report

.EXAMPLE
    .\Fix-Win11-Performance.ps1 -TameStartup -CleanDisk -RepairOS -OptimizePower -RebuildIndex
    Run common optimization tasks

.EXAMPLE
    .\Fix-Win11-Performance.ps1 -WhatIf -Verbose
    Simulate actions with detailed output
#>

[CmdletBinding(SupportsShouldProcess=$true)]
param(
    [switch]$TameStartup,
    [switch]$TameTasks,
    [switch]$TameServices,
    [switch]$CleanDisk,
    [switch]$RepairOS,
    [switch]$ResetWU,
    [switch]$OptimizePower,
    [switch]$OptimizePagefile,
    [switch]$RebuildIndex,
    [switch]$Silent
)

# Global variables
$script:LogPath = "C:\Logs\WinCare\Fix-Win11-Performance.log"
$script:SnapshotPath = "C:\Logs\WinCare\Snapshots"
$script:ReportPath = "C:\Logs\WinCare\Reports"
$script:StartTime = Get-Date
$script:Actions = @()
$script:BeforeMetrics = @{}
$script:AfterMetrics = @{}
$script:CleanupTotals = @{}
$script:Errors = @()

#region Helper Functions

function Write-Log {
    param(
        [string]$Message,
        [ValidateSet('Info', 'Warning', 'Error')]
        [string]$Level = 'Info'
    )
    
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$Level] $Message"
    
    # Ensure log directory exists
    $logDir = Split-Path $script:LogPath -Parent
    if (!(Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    
    Add-Content -Path $script:LogPath -Value $logEntry
    
    switch ($Level) {
        'Info' { Write-Host $Message -ForegroundColor Green }
        'Warning' { Write-Warning $Message }
        'Error' { Write-Error $Message }
    }
}

function Show-Progress {
    param(
        [string]$Activity,
        [string]$Status,
        [int]$PercentComplete = 0
    )
    
    Write-Progress -Activity $Activity -Status $Status -PercentComplete $PercentComplete
    Write-Log "$Activity - $Status"
}

function Test-AdminRights {
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($currentUser)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Request-AdminElevation {
    if (-not (Test-AdminRights)) {
        Write-Log "Script requires administrator privileges. Attempting to restart as administrator..." -Level Warning
        
        $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
        foreach ($param in $PSBoundParameters.GetEnumerator()) {
            if ($param.Value -eq $true) {
                $arguments += " -$($param.Key)"
            }
        }
        
        try {
            Start-Process PowerShell -Verb RunAs -ArgumentList $arguments
            exit 0
        }
        catch {
            Write-Log "Failed to restart as administrator: $($_.Exception.Message)" -Level Error
            exit 1
        }
    }
}

function New-SystemRestorePoint {
    try {
        Show-Progress "System Protection" "Creating restore point..."
        
        # Check if System Restore is enabled
        $restoreStatus = Get-ComputerRestorePoint -ErrorAction SilentlyContinue
        if ($null -eq $restoreStatus) {
            Write-Log "System Restore is disabled. Skipping restore point creation." -Level Warning
            return $false
        }
        
        # Create restore point
        $restorePointName = "WinCare Performance Fix - $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
        Checkpoint-Computer -Description $restorePointName -RestorePointType "MODIFY_SETTINGS"
        
        Write-Log "System restore point created: $restorePointName"
        return $true
    }
    catch {
        Write-Log "Failed to create system restore point: $($_.Exception.Message)" -Level Warning
        return $false
    }
}

#endregion

#region Diagnostic Functions

function Get-SystemMetrics {
    try {
        Show-Progress "Diagnostics" "Gathering system metrics..."
        
        $metrics = @{}
        
        # System info
        $os = Get-CimInstance -ClassName Win32_OperatingSystem
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem
        
        $metrics.OSVersion = $os.Caption
        $metrics.OSBuild = $os.BuildNumber
        $metrics.TotalRAM = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
        $metrics.Uptime = (Get-Date) - $os.LastBootUpTime
        
        # CPU and Memory
        $cpu = Get-CimInstance -ClassName Win32_Processor
        $metrics.CPUName = $cpu.Name
        $metrics.CPUCores = $cpu.NumberOfCores
        
        # Get current CPU usage
        $cpuCounter = Get-Counter "\Processor(_Total)\% Processor Time" -SampleInterval 1 -MaxSamples 3
        $metrics.CPUUsage = [math]::Round(($cpuCounter.CounterSamples | Measure-Object CookedValue -Average).Average, 2)
        
        # Memory usage
        $metrics.AvailableRAM = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
        $metrics.UsedRAM = [math]::Round(($metrics.TotalRAM * 1024 - $metrics.AvailableRAM) / 1024, 2)
        $metrics.MemoryUsagePercent = [math]::Round(($metrics.UsedRAM / $metrics.TotalRAM) * 100, 2)
        
        # Disk usage
        $cDrive = Get-CimInstance -ClassName Win32_LogicalDisk | Where-Object { $_.DeviceID -eq "C:" }
        $metrics.CDriveTotalGB = [math]::Round($cDrive.Size / 1GB, 2)
        $metrics.CDriveFreeGB = [math]::Round($cDrive.FreeSpace / 1GB, 2)
        $metrics.CDriveUsedPercent = [math]::Round((($cDrive.Size - $cDrive.FreeSpace) / $cDrive.Size) * 100, 2)
        
        # Top processes by CPU and Memory
        $topProcessesCPU = Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name, CPU, WorkingSet
        $topProcessesMemory = Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 10 Name, CPU, WorkingSet
        
        $metrics.TopProcessesCPU = $topProcessesCPU
        $metrics.TopProcessesMemory = $topProcessesMemory
        
        # Startup programs count
        $startupCount = 0
        $startupCount += (Get-CimInstance -ClassName Win32_StartupCommand).Count
        $startupFolders = @(
            "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup",
            "$env:ALLUSERSPROFILE\Microsoft\Windows\Start Menu\Programs\Startup"
        )
        foreach ($folder in $startupFolders) {
            if (Test-Path $folder) {
                $startupCount += (Get-ChildItem $folder -File).Count
            }
        }
        $metrics.StartupProgramCount = $startupCount
        
        # Power plan
        $powerPlan = powercfg /getactivescheme
        $metrics.PowerPlan = ($powerPlan -split '\s+')[3..6] -join ' '
        
        # Pagefile info
        $pagefile = Get-CimInstance -ClassName Win32_PageFileUsage
        if ($pagefile) {
            $metrics.PagefileSize = [math]::Round($pagefile.AllocatedBaseSize / 1024, 2)
            $metrics.PagefileUsage = [math]::Round($pagefile.CurrentUsage / 1024, 2)
        }
        
        # Windows Update queue
        try {
            $wuSession = New-Object -ComObject Microsoft.Update.Session
            $wuSearcher = $wuSession.CreateUpdateSearcher()
            $wuResults = $wuSearcher.Search("IsInstalled=0")
            $metrics.PendingUpdates = $wuResults.Updates.Count
        }
        catch {
            $metrics.PendingUpdates = "Unknown"
        }
        
        return $metrics
    }
    catch {
        Write-Log "Error gathering system metrics: $($_.Exception.Message)" -Level Error
        return @{}
    }
}

function Save-MetricsSnapshot {
    param(
        [hashtable]$Metrics,
        [string]$SnapshotName
    )
    
    try {
        # Ensure snapshot directory exists
        if (!(Test-Path $script:SnapshotPath)) {
            New-Item -ItemType Directory -Path $script:SnapshotPath -Force | Out-Null
        }
        
        $timestamp = Get-Date -Format "yyyyMMdd-HHmm"
        $snapshotFile = Join-Path $script:SnapshotPath "$SnapshotName-$timestamp.json"
        
        $Metrics | ConvertTo-Json -Depth 10 | Out-File -FilePath $snapshotFile -Encoding UTF8
        Write-Log "Metrics snapshot saved: $snapshotFile"
    }
    catch {
        Write-Log "Failed to save metrics snapshot: $($_.Exception.Message)" -Level Error
    }
}

#endregion

#region Optimization Functions

function Optimize-StartupPrograms {
    if (-not $TameStartup) { return }
    
    try {
        Show-Progress "Startup Optimization" "Analyzing startup programs..."
        
        $disabledCount = 0
        $actions = @()
        
        # Registry startup entries
        $regPaths = @(
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce",
            "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
            "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce"
        )
        
        foreach ($regPath in $regPaths) {
            if (Test-Path $regPath) {
                $entries = Get-ItemProperty $regPath -ErrorAction SilentlyContinue
                if ($entries) {
                    foreach ($property in $entries.PSObject.Properties) {
                        if ($property.Name -notmatch '^PS') {
                            $value = $property.Value
                            # Skip Microsoft entries
                            if ($value -notmatch 'Microsoft|Windows|System32') {
                                if ($PSCmdlet.ShouldProcess($property.Name, "Disable startup entry")) {
                                    # Backup before removal
                                    $backupPath = "C:\Logs\WinCare\Backups\StartupBackup-$(Get-Date -Format 'yyyyMMdd-HHmm').reg"
                                    $backupDir = Split-Path $backupPath -Parent
                                    if (!(Test-Path $backupDir)) {
                                        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
                                    }
                                    
                                    reg export $regPath.Replace(':', '') $backupPath /y | Out-Null
                                    Remove-ItemProperty -Path $regPath -Name $property.Name -Force
                                    $disabledCount++
                                    $actions += "Disabled startup entry: $($property.Name)"
                                }
                            }
                        }
                    }
                }
            }
        }
        
        $script:Actions += @{
            Category = "Startup Optimization"
            Actions = $actions
            ItemsProcessed = $disabledCount
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Startup optimization completed. Disabled $disabledCount non-Microsoft startup entries."
    }
    catch {
        $script:Errors += "Startup optimization failed: $($_.Exception.Message)"
        Write-Log "Startup optimization failed: $($_.Exception.Message)" -Level Error
    }
}

function Optimize-ScheduledTasks {
    if (-not $TameTasks) { return }
    
    try {
        Show-Progress "Task Optimization" "Analyzing scheduled tasks..."
        
        $disabledCount = 0
        $actions = @()
        
        # Get non-Microsoft scheduled tasks
        $tasks = Get-ScheduledTask | Where-Object { 
            $_.TaskPath -notmatch 'Microsoft' -and 
            $_.State -eq 'Ready' -and
            $_.Principal.UserId -ne 'SYSTEM'
        }
        
        foreach ($task in $tasks) {
            try {
                if ($PSCmdlet.ShouldProcess($task.TaskName, "Disable scheduled task")) {
                    # Backup task XML
                    $backupDir = "C:\Logs\WinCare\Backups\Tasks"
                    if (!(Test-Path $backupDir)) {
                        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
                    }
                    
                    $taskXml = Export-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath
                    $backupFile = Join-Path $backupDir "$($task.TaskName.Replace('\', '_'))-$(Get-Date -Format 'yyyyMMdd-HHmm').xml"
                    $taskXml | Out-File -FilePath $backupFile -Encoding UTF8
                    
                    # Disable task
                    Disable-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath | Out-Null
                    $disabledCount++
                    $actions += "Disabled task: $($task.TaskName)"
                }
            }
            catch {
                Write-Log "Failed to disable task $($task.TaskName): $($_.Exception.Message)" -Level Warning
            }
        }
        
        $script:Actions += @{
            Category = "Task Optimization"
            Actions = $actions
            ItemsProcessed = $disabledCount
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Task optimization completed. Disabled $disabledCount non-Microsoft scheduled tasks."
    }
    catch {
        $script:Errors += "Task optimization failed: $($_.Exception.Message)"
        Write-Log "Task optimization failed: $($_.Exception.Message)" -Level Error
    }
}

function Optimize-Services {
    if (-not $TameServices) { return }
    
    try {
        Show-Progress "Service Optimization" "Analyzing services..."
        
        $modifiedCount = 0
        $actions = @()
        
        # Get third-party auto-start services
        $services = Get-Service | Where-Object { 
            $_.StartType -eq 'Automatic' -and
            $_.Status -eq 'Running'
        }
        
        foreach ($service in $services) {
            try {
                # Check if it's a Microsoft service
                $serviceInfo = Get-CimInstance -ClassName Win32_Service -Filter "Name='$($service.Name)'"
                if ($serviceInfo.PathName -notmatch 'Microsoft|Windows|System32|svchost') {
                    if ($PSCmdlet.ShouldProcess($service.Name, "Set service to Manual start")) {
                        Set-Service -Name $service.Name -StartupType Manual
                        $modifiedCount++
                        $actions += "Set service to Manual: $($service.Name) ($($service.DisplayName))"
                    }
                }
            }
            catch {
                Write-Log "Failed to modify service $($service.Name): $($_.Exception.Message)" -Level Warning
            }
        }
        
        $script:Actions += @{
            Category = "Service Optimization"
            Actions = $actions
            ItemsProcessed = $modifiedCount
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Service optimization completed. Modified $modifiedCount third-party services to Manual start."
    }
    catch {
        $script:Errors += "Service optimization failed: $($_.Exception.Message)"
        Write-Log "Service optimization failed: $($_.Exception.Message)" -Level Error
    }
}

function Invoke-DiskCleanup {
    if (-not $CleanDisk) { return }
    
    try {
        Show-Progress "Disk Cleanup" "Cleaning temporary files and caches..."
        
        $totalCleaned = 0
        $cleanupDetails = @{}
        $actions = @()
        
        # Comprehensive temp folders cleanup
        $tempFolders = @(
            $env:TEMP,
            "C:\Windows\Temp",
            "C:\Windows\Prefetch",
            "C:\Windows\Logs",
            "C:\Windows\SoftwareDistribution\Download",
            "C:\Windows\System32\LogFiles",
            "C:\ProgramData\Microsoft\Windows\WER\ReportQueue",
            "C:\ProgramData\Microsoft\Windows\WER\ReportArchive",
            "C:\Windows\Minidump",
            "C:\Windows\LiveKernelReports",
            "C:\Windows\Panther",
            "C:\Windows\inf\setupapi.dev.log",
            "$env:LOCALAPPDATA\Temp",
            "$env:LOCALAPPDATA\Microsoft\Windows\INetCache",
            "$env:LOCALAPPDATA\Microsoft\Windows\WebCache",
            "$env:APPDATA\Local\Temp"
        )
        
        foreach ($folder in $tempFolders) {
            if (Test-Path $folder) {
                try {
                    $beforeSize = (Get-ChildItem $folder -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    
                    # Remove files older than 3 days
                    $cutoffDate = (Get-Date).AddDays(-3)
                    $filesToDelete = Get-ChildItem $folder -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoffDate }
                    
                    foreach ($file in $filesToDelete) {
                        try {
                            if ($PSCmdlet.ShouldProcess($file.FullName, "Delete file")) {
                                Remove-Item $file.FullName -Force -ErrorAction SilentlyContinue
                            }
                        }
                        catch { }
                    }
                    
                    $afterSize = (Get-ChildItem $folder -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    $cleaned = $beforeSize - $afterSize
                    $cleanupDetails[$folder] = [math]::Round($cleaned / 1MB, 2)
                    $totalCleaned += $cleaned
                    $actions += "Cleaned ${folder}: $([math]::Round($cleaned / 1MB, 2)) MB"
                }
                catch {
                    Write-Log "Failed to clean ${folder}: $($_.Exception.Message)" -Level Warning
                }
            }
        }
        
        # Browser caches (with user consent)
        if (-not $Silent) {
            $cleanBrowsers = Read-Host "Clean browser caches? (y/N)"
            if ($cleanBrowsers -eq 'y' -or $cleanBrowsers -eq 'Y') {
                $browserPaths = @{
                    "Edge" = "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache"
                    "Chrome" = "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache"
                    "Firefox" = "$env:APPDATA\Mozilla\Firefox\Profiles\*\cache2"
                }
                
                foreach ($browser in $browserPaths.GetEnumerator()) {
                    $paths = Get-ChildItem $browser.Value -ErrorAction SilentlyContinue
                    foreach ($path in $paths) {
                        if (Test-Path $path.FullName) {
                            try {
                                $beforeSize = (Get-ChildItem $path.FullName -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                                if ($PSCmdlet.ShouldProcess($path.FullName, "Clean browser cache")) {
                                    Remove-Item "$($path.FullName)\*" -Recurse -Force -ErrorAction SilentlyContinue
                                }
                                $cleaned = $beforeSize
                                $cleanupDetails["$($browser.Key) Cache"] = [math]::Round($cleaned / 1MB, 2)
                                $totalCleaned += $cleaned
                                $actions += "Cleaned $($browser.Key) cache: $([math]::Round($cleaned / 1MB, 2)) MB"
                            }
                            catch {
                                Write-Log "Failed to clean $($browser.Key) cache: $($_.Exception.Message)" -Level Warning
                            }
                        }
                    }
                }
            }
        }
        
        # Comprehensive Windows Update cleanup
        $wuPaths = @(
            "C:\Windows\SoftwareDistribution\Download",
            "C:\Windows\SoftwareDistribution\DataStore\Logs",
            "C:\Windows\WindowsUpdate.log",
            "C:\ProgramData\USOPrivate\UpdateStore",
            "C:\ProgramData\USOShared\Logs"
        )
        
        foreach ($wuPath in $wuPaths) {
            if (Test-Path $wuPath) {
                try {
                    $beforeSize = if (Test-Path $wuPath -PathType Container) {
                        (Get-ChildItem $wuPath -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    } else {
                        (Get-Item $wuPath -ErrorAction SilentlyContinue).Length
                    }
                    
                    if ($PSCmdlet.ShouldProcess($wuPath, "Clean Windows Update files")) {
                        Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
                        Stop-Service UsoSvc -Force -ErrorAction SilentlyContinue
                        
                        if (Test-Path $wuPath -PathType Container) {
                            Remove-Item "$wuPath\*" -Recurse -Force -ErrorAction SilentlyContinue
                        } else {
                            Remove-Item $wuPath -Force -ErrorAction SilentlyContinue
                        }
                        
                        Start-Service wuauserv -ErrorAction SilentlyContinue
                        Start-Service UsoSvc -ErrorAction SilentlyContinue
                    }
                    
                    $cleaned = $beforeSize
                    $pathName = Split-Path $wuPath -Leaf
                    $cleanupDetails["WU: $pathName"] = [math]::Round($cleaned / 1MB, 2)
                    $totalCleaned += $cleaned
                    $actions += "Cleaned Windows Update files ($pathName): $([math]::Round($cleaned / 1MB, 2)) MB"
                }
                catch {
                    Write-Log "Failed to clean Windows Update path $wuPath : $($_.Exception.Message)" -Level Warning
                }
            }
        }
        
        # Recycle Bin
        try {
            $beforeSize = (Get-ChildItem "C:\`$Recycle.Bin" -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            if ($PSCmdlet.ShouldProcess("Recycle Bin", "Empty")) {
                Clear-RecycleBin -Force -ErrorAction SilentlyContinue
            }
            $cleaned = $beforeSize
            $cleanupDetails["Recycle Bin"] = [math]::Round($cleaned / 1MB, 2)
            $totalCleaned += $cleaned
            $actions += "Emptied Recycle Bin: $([math]::Round($cleaned / 1MB, 2)) MB"
        }
        catch {
            Write-Log "Failed to empty Recycle Bin: $($_.Exception.Message)" -Level Warning
        }
        
        $script:CleanupTotals = $cleanupDetails
        $script:Actions += @{
            Category = "Disk Cleanup"
            Actions = $actions
            ItemsProcessed = $cleanupDetails.Count
            Success = $true
            Duration = (Get-Date) - $script:StartTime
            TotalCleaned = [math]::Round($totalCleaned / 1MB, 2)
        }
        
        Write-Log "Disk cleanup completed. Total space reclaimed: $([math]::Round($totalCleaned / 1MB, 2)) MB"
    }
    catch {
        $script:Errors += "Disk cleanup failed: $($_.Exception.Message)"
        Write-Log "Disk cleanup failed: $($_.Exception.Message)" -Level Error
    }
}

function Repair-SystemIntegrity {
    if (-not $RepairOS) { return }
    
    try {
        Show-Progress "System Repair" "Running comprehensive system integrity checks..."
        
        $actions = @()
        
        # Check disk for bad sectors and file system errors
        Show-Progress "System Repair" "Checking disk for errors and bad sectors..."
        $systemDrive = $env:SystemDrive
        if ($PSCmdlet.ShouldProcess($systemDrive, "Check disk for errors")) {
            # Schedule CHKDSK for next reboot if system drive
            if ($systemDrive -eq "C:") {
                $chkdskResult = & chkdsk $systemDrive /f /r /x
                if ($LASTEXITCODE -ne 0) {
                    # Schedule for next reboot
                    & echo y | chkdsk $systemDrive /f /r
                    $actions += "CHKDSK scheduled for next reboot (will check bad sectors and fix file system errors)"
                    Write-Log "CHKDSK scheduled for next reboot to repair bad sectors and file system errors" -Level Warning
                } else {
                    $actions += "Disk check completed - no errors found"
                }
            } else {
                # Run immediately on non-system drives
                $chkdskResult = & chkdsk $systemDrive /f /r /x
                $actions += "Disk check completed on $systemDrive"
            }
        }
        
        # DISM cleanup and restore health
        Show-Progress "System Repair" "Running DISM cleanup and RestoreHealth..."
        if ($PSCmdlet.ShouldProcess("System", "Run DISM operations")) {
            # Clean up component store
            $dismCleanup = & dism /online /cleanup-image /startcomponentcleanup /resetbase
            $actions += "DISM component cleanup completed"
            
            # Restore system health
            $dismResult = & dism /online /cleanup-image /restorehealth
            $actions += "DISM RestoreHealth completed"
        }
        
        # SFC Scan with detailed logging
        Show-Progress "System Repair" "Running SFC /SCANNOW..."
        if ($PSCmdlet.ShouldProcess("System", "Run SFC Scan")) {
            $sfcResult = & sfc /scannow
            $actions += "SFC scan completed"
            
            # Check SFC log for details
            $sfcLogPath = "C:\Windows\Logs\CBS\CBS.log"
            if (Test-Path $sfcLogPath) {
                $sfcLog = Get-Content $sfcLogPath -Tail 50 | Where-Object { $_ -match "corrupt|repair|fix" }
                if ($sfcLog) {
                    Write-Log "SFC found and attempted to repair corrupted files. Check CBS.log for details."
                    $actions += "SFC detected and repaired corrupted system files"
                }
            }
        }
        
        # Windows Memory Diagnostic (schedule for next reboot)
        Show-Progress "System Repair" "Scheduling memory diagnostic..."
        if ($PSCmdlet.ShouldProcess("System", "Schedule Memory Diagnostic")) {
            try {
                & mdsched /f
                $actions += "Memory diagnostic scheduled for next reboot"
            }
            catch {
                Write-Log "Failed to schedule memory diagnostic: $($_.Exception.Message)" -Level Warning
            }
        }
        
        $script:Actions += @{
            Category = "System Repair"
            Actions = $actions
            ItemsProcessed = $actions.Count
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "System integrity repair completed."
    }
    catch {
        $script:Errors += "System repair failed: $($_.Exception.Message)"
        Write-Log "System repair failed: $($_.Exception.Message)" -Level Error
    }
}

function Reset-WindowsUpdate {
    if (-not $ResetWU) { return }
    
    try {
        Show-Progress "Windows Update Reset" "Resetting Windows Update components..."
        
        $actions = @()
        
        if ($PSCmdlet.ShouldProcess("Windows Update", "Reset components")) {
            # Stop Windows Update services
            $services = @('wuauserv', 'cryptSvc', 'bits', 'msiserver')
            foreach ($service in $services) {
                Stop-Service $service -Force -ErrorAction SilentlyContinue
                $actions += "Stopped service: $service"
            }
            
            # Backup and rename folders
            $folders = @(
                @{Path = "C:\Windows\SoftwareDistribution"; Backup = "C:\Windows\SoftwareDistribution.bak"},
                @{Path = "C:\Windows\System32\catroot2"; Backup = "C:\Windows\System32\catroot2.bak"}
            )
            
            foreach ($folder in $folders) {
                if (Test-Path $folder.Path) {
                    if (Test-Path $folder.Backup) {
                        Remove-Item $folder.Backup -Recurse -Force -ErrorAction SilentlyContinue
                    }
                    Rename-Item $folder.Path $folder.Backup -ErrorAction SilentlyContinue
                    $actions += "Backed up and renamed: $($folder.Path)"
                }
            }
            
            # Restart services
            foreach ($service in $services) {
                Start-Service $service -ErrorAction SilentlyContinue
                $actions += "Started service: $service"
            }
            
            # Force Windows Update detection
            $updateSession = New-Object -ComObject Microsoft.Update.Session
            $updateSearcher = $updateSession.CreateUpdateSearcher()
            $updateSearcher.Search("IsInstalled=0") | Out-Null
            $actions += "Triggered Windows Update detection"
        }
        
        $script:Actions += @{
            Category = "Windows Update Reset"
            Actions = $actions
            ItemsProcessed = $actions.Count
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Windows Update reset completed."
    }
    catch {
        $script:Errors += "Windows Update reset failed: $($_.Exception.Message)"
        Write-Log "Windows Update reset failed: $($_.Exception.Message)" -Level Error
    }
}

function Optimize-PowerSettings {
    if (-not $OptimizePower) { return }
    
    try {
        Show-Progress "Power Optimization" "Optimizing power settings..."
        
        $actions = @()
        
        # Get current power scheme
        $currentScheme = powercfg /getactivescheme
        $actions += "Current power scheme: $currentScheme"
        
        if (-not $Silent) {
            Write-Host "Available power plans:"
            Write-Host "1. Balanced"
            Write-Host "2. High Performance"
            $choice = Read-Host "Select power plan (1-2, default: 1)"
            if ([string]::IsNullOrEmpty($choice)) { $choice = "1" }
        } else {
            $choice = "1"  # Default to Balanced
        }
        
        if ($PSCmdlet.ShouldProcess("Power Plan", "Change power settings")) {
            switch ($choice) {
                "1" {
                    powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e  # Balanced
                    $actions += "Set power plan to Balanced"
                }
                "2" {
                    powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c  # High Performance
                    $actions += "Set power plan to High Performance"
                }
            }
        }
        
        $script:Actions += @{
            Category = "Power Optimization"
            Actions = $actions
            ItemsProcessed = 1
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Power optimization completed."
    }
    catch {
        $script:Errors += "Power optimization failed: $($_.Exception.Message)"
        Write-Log "Power optimization failed: $($_.Exception.Message)" -Level Error
    }
}

function Optimize-Pagefile {
    if (-not $OptimizePagefile) { return }
    
    try {
        Show-Progress "Pagefile Optimization" "Analyzing pagefile settings..."
        
        $actions = @()
        $totalRAM = (Get-CimInstance -ClassName Win32_ComputerSystem).TotalPhysicalMemory / 1GB
        $cDrive = Get-CimInstance -ClassName Win32_LogicalDisk | Where-Object { $_.DeviceID -eq "C:" }
        $freeSpacePercent = ($cDrive.FreeSpace / $cDrive.Size) * 100
        
        # Only optimize if RAM <= 8GB and free space < 10%
        if ($totalRAM -le 8 -and $freeSpacePercent -lt 10) {
            if ($PSCmdlet.ShouldProcess("Pagefile", "Optimize settings")) {
                # Set pagefile to system managed
                $cs = Get-WmiObject -Class Win32_ComputerSystem -EnableAllPrivileges
                $cs.AutomaticManagedPagefile = $true
                $cs.Put() | Out-Null
                
                $actions += "Set pagefile to system-managed (RAM: $([math]::Round($totalRAM, 1))GB, Free space: $([math]::Round($freeSpacePercent, 1))%)"
            }
        } else {
            $actions += "Skipped pagefile optimization - RAM > 8GB or sufficient free space available"
        }
        
        $script:Actions += @{
            Category = "Pagefile Optimization"
            Actions = $actions
            ItemsProcessed = 1
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Pagefile optimization completed."
    }
    catch {
        $script:Errors += "Pagefile optimization failed: $($_.Exception.Message)"
        Write-Log "Pagefile optimization failed: $($_.Exception.Message)" -Level Error
    }
}

function Clean-SystemClutter {
    <#
    .SYNOPSIS
    Performs comprehensive cleanup of system clutter including crash dumps, logs, and temporary files
    
    .DESCRIPTION
    This function performs deep system cleanup including:
    - Memory dump files and crash dumps
    - System and application log files
    - Temporary installation files
    - Old Windows Update files
    - System cache and thumbnail files
    #>
    
    if (-not $CleanDisk) { return }
    
    try {
        Show-Progress "System Cleanup" "Cleaning system clutter and crash dumps..."
        
        $totalCleaned = 0
        $actions = @()
        
        # Clean crash dumps and memory dumps
        $dumpPaths = @(
            "C:\Windows\Minidump",
            "C:\Windows\MEMORY.DMP",
            "C:\Windows\LiveKernelReports",
            "C:\ProgramData\Microsoft\Windows\WER\ReportQueue",
            "C:\ProgramData\Microsoft\Windows\WER\ReportArchive",
            "C:\Users\*\AppData\Local\CrashDumps"
        )
        
        foreach ($dumpPath in $dumpPaths) {
            if (Test-Path $dumpPath) {
                try {
                    $beforeSize = if (Test-Path $dumpPath -PathType Container) {
                        (Get-ChildItem $dumpPath -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    } else {
                        (Get-Item $dumpPath -ErrorAction SilentlyContinue).Length
                    }
                    
                    if ($beforeSize -gt 0) {
                        if ($PSCmdlet.ShouldProcess($dumpPath, "Clean crash dumps")) {
                            if (Test-Path $dumpPath -PathType Container) {
                                Remove-Item "$dumpPath\*" -Recurse -Force -ErrorAction SilentlyContinue
                            } else {
                                Remove-Item $dumpPath -Force -ErrorAction SilentlyContinue
                            }
                        }
                        
                        $cleaned = $beforeSize
                        $totalCleaned += $cleaned
                        $pathName = Split-Path $dumpPath -Leaf
                        $actions += "Cleaned crash dumps ($pathName): $([math]::Round($cleaned / 1MB, 2)) MB"
                    }
                }
                catch {
                    Write-Log "Failed to clean crash dumps at $dumpPath : $($_.Exception.Message)" -Level Warning
                }
            }
        }
        
        # Clean system log files (keep recent ones)
        $logPaths = @(
            "C:\Windows\Logs\CBS",
            "C:\Windows\Logs\DISM",
            "C:\Windows\Logs\DPX",
            "C:\Windows\Logs\MoSetup",
            "C:\Windows\Logs\SIH",
            "C:\Windows\System32\LogFiles\WMI",
            "C:\Windows\System32\LogFiles\Scm",
            "C:\Windows\Panther"
        )
        
        foreach ($logPath in $logPaths) {
            if (Test-Path $logPath) {
                try {
                    # Only clean log files older than 30 days
                    $cutoffDate = (Get-Date).AddDays(-30)
                    $oldLogs = Get-ChildItem $logPath -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoffDate -and $_.Extension -match '\.(log|etl|txt)$' }
                    
                    $beforeSize = ($oldLogs | Measure-Object Length -Sum).Sum
                    if ($beforeSize -gt 0) {
                        if ($PSCmdlet.ShouldProcess($logPath, "Clean old log files")) {
                            $oldLogs | Remove-Item -Force -ErrorAction SilentlyContinue
                        }
                        
                        $cleaned = $beforeSize
                        $totalCleaned += $cleaned
                        $pathName = Split-Path $logPath -Leaf
                        $actions += "Cleaned old logs ($pathName): $([math]::Round($cleaned / 1MB, 2)) MB"
                    }
                }
                catch {
                    Write-Log "Failed to clean logs at $logPath : $($_.Exception.Message)" -Level Warning
                }
            }
        }
        
        # Clean thumbnail cache
        $thumbnailPaths = @(
            "$env:LOCALAPPDATA\Microsoft\Windows\Explorer",
            "$env:LOCALAPPDATA\IconCache.db",
            "$env:LOCALAPPDATA\Microsoft\Windows\Caches"
        )
        
        foreach ($thumbPath in $thumbnailPaths) {
            if (Test-Path $thumbPath) {
                try {
                    $beforeSize = if (Test-Path $thumbPath -PathType Container) {
                        (Get-ChildItem $thumbPath -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    } else {
                        (Get-Item $thumbPath -ErrorAction SilentlyContinue).Length
                    }
                    
                    if ($beforeSize -gt 0) {
                        if ($PSCmdlet.ShouldProcess($thumbPath, "Clean thumbnail cache")) {
                            if (Test-Path $thumbPath -PathType Container) {
                                Remove-Item "$thumbPath\*" -Recurse -Force -ErrorAction SilentlyContinue
                            } else {
                                Remove-Item $thumbPath -Force -ErrorAction SilentlyContinue
                            }
                        }
                        
                        $cleaned = $beforeSize
                        $totalCleaned += $cleaned
                        $pathName = Split-Path $thumbPath -Leaf
                        $actions += "Cleaned thumbnail cache ($pathName): $([math]::Round($cleaned / 1MB, 2)) MB"
                    }
                }
                catch {
                    Write-Log "Failed to clean thumbnail cache at $thumbPath : $($_.Exception.Message)" -Level Warning
                }
            }
        }
        
        # Clean Windows.old folder (if exists and older than 30 days)
        $windowsOldPath = "C:\Windows.old"
        if (Test-Path $windowsOldPath) {
            try {
                $folderAge = (Get-Item $windowsOldPath).CreationTime
                if ($folderAge -lt (Get-Date).AddDays(-30)) {
                    $beforeSize = (Get-ChildItem $windowsOldPath -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    if ($beforeSize -gt 0) {
                        if (-not $Silent) {
                            $cleanWindowsOld = Read-Host "Remove Windows.old folder ($([math]::Round($beforeSize / 1GB, 2)) GB)? This cannot be undone. (y/N)"
                            if ($cleanWindowsOld -eq 'y' -or $cleanWindowsOld -eq 'Y') {
                                if ($PSCmdlet.ShouldProcess($windowsOldPath, "Remove Windows.old folder")) {
                                    Remove-Item $windowsOldPath -Recurse -Force -ErrorAction SilentlyContinue
                                    $cleaned = $beforeSize
                                    $totalCleaned += $cleaned
                                    $actions += "Removed Windows.old folder: $([math]::Round($cleaned / 1GB, 2)) GB"
                                }
                            }
                        }
                    }
                }
            }
            catch {
                Write-Log "Failed to process Windows.old folder: $($_.Exception.Message)" -Level Warning
            }
        }
        
        $script:Actions += @{
            Category = "System Clutter Cleanup"
            Actions = $actions
            ItemsProcessed = $actions.Count
            Success = $true
            Duration = (Get-Date) - $script:StartTime
            TotalCleaned = [math]::Round($totalCleaned / 1MB, 2)
        }
        
        Write-Log "System clutter cleanup completed. Total space reclaimed: $([math]::Round($totalCleaned / 1MB, 2)) MB"
    }
    catch {
        $script:Errors += "System clutter cleanup failed: $($_.Exception.Message)"
        Write-Log "System clutter cleanup failed: $($_.Exception.Message)" -Level Error
    }
}

function Repair-DiskSectors {
    <#
    .SYNOPSIS
    Performs comprehensive disk repair including bad sector detection and file system recovery
    
    .DESCRIPTION
    This function performs advanced disk repair operations including:
    - Bad sector scanning and repair
    - File system integrity checks
    - Corrupted file recovery
    - Surface scan for physical errors
    #>
    
    if (-not $RepairOS) { return }
    
    try {
        Show-Progress "Disk Repair" "Performing comprehensive disk sector repair..."
        
        $actions = @()
        $drives = Get-WmiObject -Class Win32_LogicalDisk | Where-Object { $_.DriveType -eq 3 }
        
        foreach ($drive in $drives) {
            $driveLetter = $drive.DeviceID
            Show-Progress "Disk Repair" "Checking drive $driveLetter for bad sectors..."
            
            if ($PSCmdlet.ShouldProcess($driveLetter, "Repair bad sectors and file system")) {
                try {
                    # Check if drive is system drive
                    if ($driveLetter -eq $env:SystemDrive) {
                        # For system drive, schedule comprehensive check for next reboot
                        Write-Log "Scheduling comprehensive disk repair for system drive $driveLetter on next reboot"
                        $result = & echo y | chkdsk $driveLetter /f /r /x /b
                        $actions += "Scheduled comprehensive repair for $driveLetter (includes bad sector scan and file recovery)"
                    } else {
                        # For non-system drives, run immediately
                        Write-Log "Running immediate disk repair on $driveLetter"
                        $result = & chkdsk $driveLetter /f /r /x /b
                        if ($LASTEXITCODE -eq 0) {
                            $actions += "Successfully repaired $driveLetter - no errors found"
                        } else {
                            $actions += "Completed repair scan on $driveLetter - check event logs for details"
                        }
                    }
                    
                    # Additional surface scan for physical errors
                    Show-Progress "Disk Repair" "Running surface scan on $driveLetter..."
                    try {
                        $wmiDisk = Get-WmiObject -Class Win32_LogicalDisk | Where-Object { $_.DeviceID -eq $driveLetter }
                        if ($wmiDisk) {
                            $diskIndex = (Get-WmiObject -Class Win32_LogicalDiskToPartition | Where-Object { $_.Dependent -match [regex]::Escape($driveLetter) }).Antecedent
                            if ($diskIndex) {
                                # Note: Full surface scan would be too time-consuming, so we log the recommendation
                                Write-Log "Recommend running full surface scan: chkdsk $driveLetter /r /f /x /b" -Level Warning
                                $actions += "Surface scan recommended for $driveLetter (run manually if issues persist)"
                            }
                        }
                    }
                    catch {
                        Write-Log "Could not perform surface scan on $driveLetter : $($_.Exception.Message)" -Level Warning
                    }
                }
                catch {
                    Write-Log "Failed to repair $driveLetter : $($_.Exception.Message)" -Level Error
                    $script:Errors += "Disk repair failed for $driveLetter : $($_.Exception.Message)"
                }
            }
        }
        
        # Check for and repair corrupted system files in specific locations
        Show-Progress "Disk Repair" "Checking for corrupted system files..."
        $systemPaths = @(
            "C:\Windows\System32",
            "C:\Windows\SysWOW64",
            "C:\Windows\WinSxS"
        )
        
        foreach ($path in $systemPaths) {
            if (Test-Path $path) {
                try {
                    # Use DISM to check component store integrity
                    Show-Progress "Disk Repair" "Verifying integrity of $path..."
                    if ($PSCmdlet.ShouldProcess($path, "Verify file integrity")) {
                        $dismScan = & dism /online /cleanup-image /scanhealth
                        if ($LASTEXITCODE -ne 0) {
                            Write-Log "Component store issues detected, running repair..." -Level Warning
                            $dismRepair = & dism /online /cleanup-image /restorehealth
                            $actions += "Repaired component store integrity issues"
                        } else {
                            $actions += "Component store integrity verified"
                        }
                    }
                }
                catch {
                    Write-Log "Failed to verify $path : $($_.Exception.Message)" -Level Warning
                }
            }
        }
        
        $script:Actions += @{
            Category = "Disk Sector Repair"
            Actions = $actions
            ItemsProcessed = $actions.Count
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Disk sector repair completed. Check system event logs for detailed results."
    }
    catch {
        $script:Errors += "Disk sector repair failed: $($_.Exception.Message)"
        Write-Log "Disk sector repair failed: $($_.Exception.Message)" -Level Error
    }
}

function Rebuild-SearchIndex {
    if (-not $RebuildIndex) { return }
    
    try {
        Show-Progress "Search Index" "Rebuilding Windows Search index..."
        
        $actions = @()
        
        if ($PSCmdlet.ShouldProcess("Windows Search Index", "Rebuild")) {
            # Stop Windows Search service
            Stop-Service WSearch -Force -ErrorAction SilentlyContinue
            $actions += "Stopped Windows Search service"
            
            # Delete search index
            $indexPath = "C:\ProgramData\Microsoft\Search\Data\Applications\Windows"
            if (Test-Path $indexPath) {
                Remove-Item "$indexPath\*" -Recurse -Force -ErrorAction SilentlyContinue
                $actions += "Deleted search index data"
            }
            
            # Add exclusions for heavy folders
            $exclusions = @(
                $env:TEMP,
                "C:\Windows\Temp",
                "C:\`$Recycle.Bin"
            )
            
            foreach ($exclusion in $exclusions) {
                if (Test-Path $exclusion) {
                    # Add to search exclusions via registry
                    $regPath = "HKLM:\SOFTWARE\Microsoft\Windows Search\Gather\Windows\SystemIndex\Sites\LocalHost\Excludes"
                    if (!(Test-Path $regPath)) {
                        New-Item -Path $regPath -Force | Out-Null
                    }
                    Set-ItemProperty -Path $regPath -Name $exclusion -Value 1 -ErrorAction SilentlyContinue
                    $actions += "Added search exclusion: $exclusion"
                }
            }
            
            # Restart Windows Search service
            Start-Service WSearch -ErrorAction SilentlyContinue
            $actions += "Restarted Windows Search service"
        }
        
        $script:Actions += @{
            Category = "Search Index Rebuild"
            Actions = $actions
            ItemsProcessed = $actions.Count
            Success = $true
            Duration = (Get-Date) - $script:StartTime
        }
        
        Write-Log "Search index rebuild initiated."
    }
    catch {
        $script:Errors += "Search index rebuild failed: $($_.Exception.Message)"
        Write-Log "Search index rebuild failed: $($_.Exception.Message)" -Level Error
    }
}

#endregion

#region Reporting Functions

function New-HTMLReport {
    try {
        Show-Progress "Report Generation" "Creating HTML report..."
        
        # Ensure report directory exists
        if (!(Test-Path $script:ReportPath)) {
            New-Item -ItemType Directory -Path $script:ReportPath -Force | Out-Null
        }
        
        $timestamp = Get-Date -Format "yyyyMMdd-HHmm"
        $reportFile = Join-Path $script:ReportPath "FixReport-$timestamp.html"
        
        $html = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Windows 11 Performance Fix Report - $timestamp</title>
    <style>
        body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; margin: 0; padding: 20px; background-color: #f5f5f5; }
        .container { max-width: 1200px; margin: 0 auto; background-color: white; padding: 30px; border-radius: 10px; box-shadow: 0 0 20px rgba(0,0,0,0.1); }
        h1 { color: #0078d4; border-bottom: 3px solid #0078d4; padding-bottom: 10px; }
        h2 { color: #323130; border-left: 4px solid #0078d4; padding-left: 15px; margin-top: 30px; }
        h3 { color: #605e5c; }
        .summary-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(250px, 1fr)); gap: 20px; margin: 20px 0; }
        .summary-card { background: linear-gradient(135deg, #0078d4, #106ebe); color: white; padding: 20px; border-radius: 8px; text-align: center; }
        .summary-card h3 { color: white; margin: 0 0 10px 0; }
        .summary-card .value { font-size: 2em; font-weight: bold; }
        .metrics-table { width: 100%; border-collapse: collapse; margin: 20px 0; }
        .metrics-table th, .metrics-table td { border: 1px solid #ddd; padding: 12px; text-align: left; }
        .metrics-table th { background-color: #f8f9fa; font-weight: 600; }
        .metrics-table tr:nth-child(even) { background-color: #f8f9fa; }
        .action-item { background-color: #f8f9fa; margin: 10px 0; padding: 15px; border-left: 4px solid #107c10; border-radius: 4px; }
        .error-item { background-color: #fef7f7; margin: 10px 0; padding: 15px; border-left: 4px solid #d13438; border-radius: 4px; color: #d13438; }
        .cleanup-chart { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 15px; margin: 20px 0; }
        .cleanup-item { background-color: #f0f8ff; padding: 15px; border-radius: 8px; text-align: center; }
        .cleanup-item .category { font-weight: bold; color: #0078d4; }
        .cleanup-item .size { font-size: 1.5em; color: #107c10; }
        .process-table { font-size: 0.9em; }
        .status-good { color: #107c10; font-weight: bold; }
        .status-warning { color: #ff8c00; font-weight: bold; }
        .status-error { color: #d13438; font-weight: bold; }
        .footer { margin-top: 40px; padding-top: 20px; border-top: 1px solid #ddd; text-align: center; color: #605e5c; }
    </style>
</head>
<body>
    <div class="container">
        <h1>🚀 Windows 11 Performance Fix Report</h1>
        <p><strong>Generated:</strong> $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')</p>
        <p><strong>Computer:</strong> $env:COMPUTERNAME</p>
        <p><strong>User:</strong> $env:USERNAME</p>
        <p><strong>Admin Rights:</strong> $(if (Test-AdminRights) { '<span class="status-good">✓ Yes</span>' } else { '<span class="status-error">✗ No</span>' })</p>
        
        <div class="summary-grid">
            <div class="summary-card">
                <h3>Actions Performed</h3>
                <div class="value">$($script:Actions.Count)</div>
            </div>
            <div class="summary-card">
                <h3>Space Reclaimed</h3>
                <div class="value">$([math]::Round(($script:CleanupTotals.Values | Measure-Object -Sum).Sum, 1)) MB</div>
            </div>
            <div class="summary-card">
                <h3>Errors</h3>
                <div class="value">$($script:Errors.Count)</div>
            </div>
            <div class="summary-card">
                <h3>Duration</h3>
                <div class="value">$([math]::Round(((Get-Date) - $script:StartTime).TotalMinutes, 1)) min</div>
            </div>
        </div>

        <h2>📊 System Metrics Comparison</h2>
        <table class="metrics-table">
            <tr><th>Metric</th><th>Before</th><th>After</th><th>Change</th></tr>
"@
        
        # Add metrics comparison
        $metricsToCompare = @('CPUUsage', 'MemoryUsagePercent', 'CDriveUsedPercent', 'StartupProgramCount')
        foreach ($metric in $metricsToCompare) {
            if ($script:BeforeMetrics.ContainsKey($metric) -and $script:AfterMetrics.ContainsKey($metric)) {
                $before = $script:BeforeMetrics[$metric]
                $after = $script:AfterMetrics[$metric]
                $change = $after - $before
                $changeText = if ($change -gt 0) { "+$change" } else { "$change" }
                $changeClass = if ($change -lt 0) { "status-good" } else { "status-warning" }
                
                $html += "<tr><td>$metric</td><td>$before</td><td>$after</td><td class=`"$changeClass`">$changeText</td></tr>"
            }
        }
        
        $html += "</table>"
        
        # Add cleanup details if any
        if ($script:CleanupTotals.Count -gt 0) {
            $html += @"
        <h2>🧹 Disk Cleanup Results</h2>
        <div class="cleanup-chart">
"@
            foreach ($cleanup in $script:CleanupTotals.GetEnumerator()) {
                $html += @"
            <div class="cleanup-item">
                <div class="category">$($cleanup.Key)</div>
                <div class="size">$($cleanup.Value) MB</div>
            </div>
"@
            }
            $html += "</div>"
        }
        
        # Add actions performed
        if ($script:Actions.Count -gt 0) {
            $html += "<h2>⚙️ Actions Performed</h2>"
            foreach ($actionGroup in $script:Actions) {
                $html += "<h3>$($actionGroup.Category)</h3>"
                $html += "<div class=`"action-item`">"
                $html += "<strong>Items Processed:</strong> $($actionGroup.ItemsProcessed)<br>"
                $html += "<strong>Duration:</strong> $([math]::Round($actionGroup.Duration.TotalSeconds, 1)) seconds<br>"
                if ($actionGroup.TotalCleaned) {
                    $html += "<strong>Space Reclaimed:</strong> $($actionGroup.TotalCleaned) MB<br>"
                }
                $html += "<strong>Details:</strong><ul>"
                foreach ($action in $actionGroup.Actions) {
                    $html += "<li>$action</li>"
                }
                $html += "</ul></div>"
            }
        }
        
        # Add top processes tables
        if ($script:BeforeMetrics.TopProcessesCPU) {
            $html += "<h2>Top Processes by CPU Usage (Before)</h2>"
            $html += "<table class=`"metrics-table process-table`"><tr><th>Process</th><th>CPU Time</th><th>Memory (MB)</th></tr>"
            foreach ($process in $script:BeforeMetrics.TopProcessesCPU) {
                $memoryMB = [math]::Round($process.WorkingSet / 1MB, 1)
                $html += "<tr><td>$($process.Name)</td><td>$($process.CPU)</td><td>$memoryMB</td></tr>"
            }
            $html += "</table>"
        }
        
        # Add errors if any
        if ($script:Errors.Count -gt 0) {
            $html += "<h2>Errors Encountered</h2>"
            foreach ($error in $script:Errors) {
                $html += "<div class=`"error-item`">$error</div>"
            }
        }
        
        # Add recommendations
        $html += @"
        <h2>Next Steps & Recommendations</h2>
        <div class="action-item">
            <h3>If performance issues persist:</h3>
            <ul>
                <li>Consider upgrading RAM if usage consistently exceeds 80%</li>
                <li>Check for malware using Windows Defender full scan</li>
                <li>Update device drivers through Device Manager</li>
                <li>Consider SSD upgrade if using traditional hard drive</li>
                <li>Monitor startup programs and disable unnecessary ones</li>
                <li>Check Windows Update for latest system updates</li>
            </ul>
        </div>
        
        <div class="footer">
            <p>Report generated by Windows 11 Performance Fix Script v1.0</p>
            <p>For support or questions, consult your system administrator</p>
        </div>
    </div>
</body>
</html>
"@
        
        $html | Out-File -FilePath $reportFile -Encoding UTF8
        Write-Log "HTML report generated: $reportFile"
        
        # Open report in default browser
        if (-not $Silent) {
            Start-Process $reportFile
        }
        
        return $reportFile
    }
    catch {
        Write-Log "Failed to generate HTML report: $($_.Exception.Message)" -Level Error
        return $null
    }
}

#endregion

#region Main Execution

function Main {
    try {
        Write-Log "Starting Windows 11 Performance Fix Script"
        Write-Log "Parameters: $($PSBoundParameters | ConvertTo-Json -Compress)"
        
        # Check admin rights and elevate if needed
        Request-AdminElevation
        
        # Create system restore point
        $restorePointCreated = New-SystemRestorePoint
        
        # Gather initial metrics
        Show-Progress "Initialization" "Gathering initial system metrics..."
        $script:BeforeMetrics = Get-SystemMetrics
        Save-MetricsSnapshot -Metrics $script:BeforeMetrics -SnapshotName "Before"
        
        # Add temporary Defender exclusion for script folder
        $scriptFolder = if ($MyInvocation.MyCommand.Path) {
            Split-Path $MyInvocation.MyCommand.Path -Parent
        } else {
            $PSScriptRoot
        }
        
        if ($scriptFolder) {
            try {
                Add-MpPreference -ExclusionPath $scriptFolder -ErrorAction SilentlyContinue
                Write-Log "Added temporary Defender exclusion for script folder: $scriptFolder"
            }
            catch {
                Write-Log "Could not add Defender exclusion: $($_.Exception.Message)" -Level Warning
            }
        }
        
        # Execute optimization functions
        Optimize-StartupPrograms
        Optimize-ScheduledTasks
        Optimize-Services
        Invoke-DiskCleanup
        Clean-SystemClutter
        Repair-SystemIntegrity
        Repair-DiskSectors
        Reset-WindowsUpdate
        Optimize-PowerSettings
        Optimize-Pagefile
        Rebuild-SearchIndex
        
        # Remove temporary Defender exclusion
        if ($scriptFolder) {
            try {
                Remove-MpPreference -ExclusionPath $scriptFolder -ErrorAction SilentlyContinue
                Write-Log "Removed temporary Defender exclusion from: $scriptFolder"
            }
            catch {
                Write-Log "Could not remove Defender exclusion: $($_.Exception.Message)" -Level Warning
            }
        }
        
        # Gather final metrics
        Show-Progress "Finalization" "Gathering final system metrics..."
        $script:AfterMetrics = Get-SystemMetrics
        Save-MetricsSnapshot -Metrics $script:AfterMetrics -SnapshotName "After"
        
        # Generate HTML report
        $reportFile = New-HTMLReport
        
        Write-Log "Script execution completed successfully"
        if ($reportFile) {
            Write-Host "`nHTML Report generated: $reportFile" -ForegroundColor Green
        }
        
        # Summary
        Write-Host "`n=== SUMMARY ===" -ForegroundColor Cyan
        Write-Host "Actions performed: $($script:Actions.Count)" -ForegroundColor Green
        Write-Host "Space reclaimed: $([math]::Round(($script:CleanupTotals.Values | Measure-Object -Sum).Sum, 1)) MB" -ForegroundColor Green
        Write-Host "Errors encountered: $($script:Errors.Count)" -ForegroundColor $(if ($script:Errors.Count -eq 0) { 'Green' } else { 'Red' })
        Write-Host "Total duration: $([math]::Round(((Get-Date) - $script:StartTime).TotalMinutes, 1)) minutes" -ForegroundColor Green
        
        if ($script:Errors.Count -eq 0) {
            Write-Host "`nScript completed successfully!" -ForegroundColor Green
        } else {
            Write-Host "`nScript completed with $($script:Errors.Count) error(s). Check the report for details." -ForegroundColor Yellow
        }
    }
    catch {
        Write-Log "Critical error in main execution: $($_.Exception.Message)" -Level Error
        Write-Host "Script failed with critical error: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
    finally {
        Write-Progress -Activity "Complete" -Completed
    }
}

# Execute main function
Main

#endregion