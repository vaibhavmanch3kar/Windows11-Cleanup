# Windows 11 Performance Fix Script

A comprehensive PowerShell script that safely diagnoses and improves Windows 11 performance without breaking essential features. The script provides step-by-step progress tracking and generates detailed HTML reports with before/after metrics.

## 🚀 Features

- **Safe Operations**: Creates system restore points and backups before making changes
- **Comprehensive Diagnostics**: Captures CPU, memory, disk usage, and process information
- **Modular Optimization**: Individual switches for different optimization categories
- **Detailed Reporting**: Generates professional HTML reports with metrics and cleanup summaries
- **User-Friendly**: Interactive prompts with safe defaults, plus silent mode for automation
- **Progress Tracking**: Real-time status updates and step-by-step progress indication

## 📋 Requirements

- Windows 11
- PowerShell 5.1 or later
- Administrator privileges (script will auto-elevate if needed)
- At least 1GB free space on C: drive for logs and backups

## 🛡️ Safety Features

- **Admin Detection**: Automatically requests elevation if not running as administrator
- **System Restore**: Creates restore point before making changes (if enabled)
- **Backup Creation**: Exports registry and task backups before modifications
- **Microsoft Protection**: Never disables Microsoft services or removes system files
- **Rollback Support**: All changes can be reversed using created backups

## 📊 What It Analyzes

- CPU and memory usage
- Disk space and usage patterns
- Top 10 processes by CPU and RAM consumption
- Startup program count
- Power plan configuration
- Pagefile settings
- Windows Update queue status
- System uptime and basic info

## ⚙️ Optimization Categories

### 🚀 Startup Optimization (`-TameStartup`)
- Disables non-Microsoft startup programs
- Backs up registry entries before removal
- Preserves Windows and system startup items

### 📅 Task Management (`-TameTasks`)
- Disables non-critical vendor scheduled tasks
- Exports task XML backups before changes
- Leaves Microsoft and system tasks untouched

### 🔧 Comprehensive System Repair (`-RepairOS`)
- Runs DISM /RestoreHealth for system image repair
- Executes SFC /SCANNOW for corrupted file recovery
- Performs CHKDSK with bad sector repair on system drives
- Validates system file integrity and repairs corruption
- Logs all repair results with detailed error reporting

### 🧹 Enhanced Disk Cleanup (`-CleanDisk`)
- Deep cleanup of temporary files and system cache
- Removes Windows Update download cache and logs
- Cleans browser caches and temporary internet files
- Empties Recycle Bin and system temporary folders
- Removes old Windows installation files and update backups
- Clears thumbnail cache and system error dump files
- Summarizes space reclaimed by category with visual reports

### 🔧 Service Optimization (`-TameServices`)
- Sets third-party auto-start services to Manual
- Only affects non-Microsoft services
- Preserves critical system services

### 🛠️ Advanced Disk Sector Repair (`-RepairOS`)
- Comprehensive bad sector scanning and repair using CHKDSK /f /r /x /b
- Schedules system drive repairs for next reboot when necessary
- Immediate repair for non-system drives
- Component store integrity verification with DISM
- Surface scan recommendations for persistent issues
- Memory diagnostic scheduling for hardware validation

### 🗑️ Deep System Clutter Cleanup (`-CleanDisk`)
- Removes crash dumps and memory dump files
- Cleans Windows Error Reporting archives
- Purges old system log files (keeps recent 30 days)
- Clears thumbnail and icon caches
- Optional Windows.old folder removal (with confirmation)
- Comprehensive temporary file cleanup across all user profiles

### 🔄 Windows Update Reset (`-ResetWU`)
- Safely stops Windows Update services
- Backs up and renames SoftwareDistribution folder
- Restarts services and triggers update detection

### ⚡ Power Optimization (`-OptimizePower`)
- Switches between Balanced and High Performance plans
- Preserves OEM custom plans in report
- Interactive selection or silent defaults

### 💾 Pagefile Optimization (`-OptimizePagefile`)
- Only modifies if RAM ≤ 8GB and free space < 10%
- Sets to system-managed by default
- Documents decision rationale in report

### 🔍 Search Index Rebuild (`-RebuildIndex`)
- Rebuilds Windows Search index
- Adds exclusions for temporary folders
- Preserves user Documents by default

## 📖 Usage Examples

### Basic Diagnostics Only
```powershell
.\Fix-Win11-Performance.ps1
```
Runs diagnostics only and generates an HTML report with system metrics.

### Common Performance Fix
```powershell
.\Fix-Win11-Performance.ps1 -TameStartup -CleanDisk -RepairOS -OptimizePower -RebuildIndex
```
Executes the most common performance optimizations safely.

### Comprehensive Cleanup
```powershell
.\Fix-Win11-Performance.ps1 -TameStartup -TameTasks -TameServices -CleanDisk -RepairOS -ResetWU -OptimizePower -OptimizePagefile -RebuildIndex
```
Runs all available optimizations.

### Silent Mode (Automation)
```powershell
.\Fix-Win11-Performance.ps1 -TameStartup -CleanDisk -OptimizePower -Silent
```
Runs with default safe choices without user prompts.

### What-If Mode (Simulation)
```powershell
.\Fix-Win11-Performance.ps1 -TameStartup -CleanDisk -WhatIf -Verbose
```
Simulates actions without making changes, with detailed output.

### Verbose Mode
```powershell
.\Fix-Win11-Performance.ps1 -TameStartup -CleanDisk -Verbose
```
Provides detailed progress information during execution.

## 📁 File Locations

### Logs
- **Main Log**: `C:\Logs\WinCare\Fix-Win11-Performance.log`
- **Snapshots**: `C:\Logs\WinCare\Snapshots\`
- **Reports**: `C:\Logs\WinCare\Reports\`

### Backups
- **Registry Backups**: `C:\Logs\WinCare\Backups\`
- **Task Backups**: `C:\Logs\WinCare\Backups\Tasks\`

## 📊 HTML Report Contents

- **System Information**: OS version, uptime, admin status
- **Metrics Comparison**: Before/after CPU, memory, disk usage
- **Action Summary**: Detailed list of all performed operations
- **Cleanup Results**: Space reclaimed by category with visual charts
- **Process Tables**: Top CPU and memory consuming processes
- **Error Log**: Any issues encountered during execution
- **Recommendations**: Next steps if problems persist

## 🔒 Security Considerations

- Script requires administrator privileges for system modifications
- Creates temporary Windows Defender exclusion during execution
- Never disables Windows Defender or security features
- All registry changes are backed up before modification
- System restore point created before major changes

## ⚠️ Important Notes

1. **Always run as Administrator** - Script will attempt auto-elevation
2. **System Restore** - Ensure System Restore is enabled for maximum safety
3. **Backup Important Data** - While script is safe, always backup critical data
4. **Review Reports** - Check generated HTML reports for detailed results
5. **Reboot Recommended** - Some optimizations may require a system restart

## 🐛 Troubleshooting

### Script Won't Run
- Ensure PowerShell execution policy allows script execution:
  ```powershell
  Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
  ```

### Permission Errors
- Right-click PowerShell and "Run as Administrator"
- Or let the script auto-elevate when prompted

### Antivirus Interference
- Temporarily disable real-time protection during script execution
- Add script folder to antivirus exclusions

### System Restore Issues
- Enable System Restore on C: drive before running
- Ensure adequate disk space for restore point creation

## 📞 Support

For issues or questions:
1. Check the generated HTML report for detailed error information
2. Review the log file at `C:\Logs\WinCare\Fix-Win11-Performance.log`
3. Consult your system administrator
4. Use Windows built-in troubleshooting tools

## 📄 License

This script is provided as-is for educational and system maintenance purposes. Use at your own discretion and always maintain proper backups.

---

**Version**: 1.0  
**Last Updated**: 2024  
**Compatibility**: Windows 11, PowerShell 5.1+