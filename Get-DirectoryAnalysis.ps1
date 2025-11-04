<#
.SYNOPSIS
    Evaluates directories and provides verbose information about files within each directory.

.DESCRIPTION
    This script analyzes one or more directories and provides comprehensive information including:
    - Total file count and directory count
    - Total size and size breakdown by file type
    - File type distribution
    - Largest files
    - Recently modified files
    - Directory structure tree
    - Detailed file attributes

.PARAMETER Path
    The path(s) to analyze. Accepts multiple paths. Defaults to current directory.

.PARAMETER Recurse
    If specified, analyzes all subdirectories recursively.

.PARAMETER MaxDepth
    Maximum depth for recursive analysis. Default is unlimited.

.PARAMETER ShowTree
    Display a visual tree structure of the directory.

.PARAMETER TopFiles
    Number of largest files to display. Default is 10.

.PARAMETER TopRecentFiles
    Number of most recently modified files to display. Default is 10.

.PARAMETER ExportToFile
    Export the analysis results to a text file.

.PARAMETER OutputPath
    Path for the exported analysis file. Defaults to "DirectoryAnalysis_<timestamp>.txt"

.EXAMPLE
    .\Get-DirectoryAnalysis.ps1
    Analyzes the current directory with default settings.

.EXAMPLE
    .\Get-DirectoryAnalysis.ps1 -Path "C:\Projects" -Recurse -ShowTree
    Analyzes C:\Projects recursively and displays directory tree.

.EXAMPLE
    .\Get-DirectoryAnalysis.ps1 -Path "C:\Data" -Recurse -TopFiles 20 -ExportToFile
    Analyzes C:\Data, shows top 20 largest files, and exports results to file.
#>

[CmdletBinding()]
param(
    [Parameter(ValueFromPipeline = $true, Position = 0)]
    [string[]]$Path = (Get-Location).Path,

    [switch]$Recurse,

    [int]$MaxDepth = [int]::MaxValue,

    [switch]$ShowTree,

    [int]$TopFiles = 10,

    [int]$TopRecentFiles = 10,

    [switch]$ExportToFile,

    [string]$OutputPath
)

function Format-FileSize {
    param([long]$Size)

    $sizes = 'B', 'KB', 'MB', 'GB', 'TB'
    $order = 0
    $value = $Size

    while ($value -ge 1024 -and $order -lt $sizes.Count - 1) {
        $order++
        $value = $value / 1024
    }

    return "{0:N2} {1}" -f $value, $sizes[$order]
}

function Get-DirectoryTree {
    param(
        [string]$Path,
        [int]$Level = 0,
        [int]$MaxDepth,
        [string]$Prefix = ""
    )

    if ($Level -ge $MaxDepth) { return }

    try {
        $items = Get-ChildItem -Path $Path -Force -ErrorAction Stop | Sort-Object { $_.PSIsContainer }, Name -Descending
        $itemCount = $items.Count

        for ($i = 0; $i -lt $itemCount; $i++) {
            $item = $items[$i]
            $isLast = ($i -eq ($itemCount - 1))

            $connector = if ($isLast) { "└── " } else { "├── " }
            $extension = if ($isLast) { "    " } else { "│   " }

            $icon = if ($item.PSIsContainer) { "[DIR]" } else { "[FILE]" }
            $size = if ($item.PSIsContainer) { "" } else { " (" + (Format-FileSize $item.Length) + ")" }

            Write-Output "$Prefix$connector$icon $($item.Name)$size"

            if ($item.PSIsContainer) {
                Get-DirectoryTree -Path $item.FullName -Level ($Level + 1) -MaxDepth $MaxDepth -Prefix "$Prefix$extension"
            }
        }
    }
    catch {
        Write-Warning "Unable to access: $Path - $($_.Exception.Message)"
    }
}

function Get-FileTypeDistribution {
    param([array]$Files)

    $distribution = $Files | Group-Object Extension | ForEach-Object {
        $ext = if ([string]::IsNullOrEmpty($_.Name)) { "(No extension)" } else { $_.Name }
        $totalSize = ($_.Group | Measure-Object -Property Length -Sum).Sum

        [PSCustomObject]@{
            Extension = $ext
            Count = $_.Count
            TotalSize = $totalSize
            FormattedSize = Format-FileSize $totalSize
            AverageSize = Format-FileSize ($totalSize / $_.Count)
        }
    } | Sort-Object TotalSize -Descending

    return $distribution
}

function Analyze-Directory {
    param([string]$TargetPath)

    Write-Host "`n" -NoNewline
    Write-Host "=" * 80 -ForegroundColor Cyan
    Write-Host "  DIRECTORY ANALYSIS: $TargetPath" -ForegroundColor Cyan
    Write-Host "=" * 80 -ForegroundColor Cyan
    Write-Host ""

    if (-not (Test-Path $TargetPath)) {
        Write-Error "Path does not exist: $TargetPath"
        return
    }

    $directoryInfo = Get-Item $TargetPath

    # Basic Directory Information
    Write-Host "Directory Information:" -ForegroundColor Yellow
    Write-Host "  Full Path:      $($directoryInfo.FullName)"
    Write-Host "  Created:        $($directoryInfo.CreationTime)"
    Write-Host "  Last Modified:  $($directoryInfo.LastWriteTime)"
    Write-Host "  Last Accessed:  $($directoryInfo.LastAccessTime)"
    Write-Host "  Attributes:     $($directoryInfo.Attributes)"
    Write-Host ""

    # Collect files and directories
    Write-Host "Scanning files and subdirectories..." -ForegroundColor Yellow

    $scanParams = @{
        Path = $TargetPath
        Force = $true
        ErrorAction = 'SilentlyContinue'
    }

    if ($Recurse) {
        $scanParams.Recurse = $true
    }

    $allItems = Get-ChildItem @scanParams
    $files = $allItems | Where-Object { -not $_.PSIsContainer }
    $directories = $allItems | Where-Object { $_.PSIsContainer }

    # Statistics
    Write-Host "`nStatistics:" -ForegroundColor Yellow
    Write-Host "  Total Directories:  $($directories.Count)"
    Write-Host "  Total Files:        $($files.Count)"

    if ($files.Count -gt 0) {
        $totalSize = ($files | Measure-Object -Property Length -Sum).Sum
        $avgSize = $totalSize / $files.Count

        Write-Host "  Total Size:         $(Format-FileSize $totalSize)"
        Write-Host "  Average File Size:  $(Format-FileSize $avgSize)"
        Write-Host "  Largest File:       $(Format-FileSize ($files | Measure-Object -Property Length -Maximum).Maximum)"
        Write-Host "  Smallest File:      $(Format-FileSize ($files | Measure-Object -Property Length -Minimum).Minimum)"
    }

    # File Type Distribution
    if ($files.Count -gt 0) {
        Write-Host "`nFile Type Distribution:" -ForegroundColor Yellow
        $distribution = Get-FileTypeDistribution -Files $files

        $distribution | Format-Table -AutoSize @{
            Label = "Extension"; Expression = { $_.Extension }; Width = 15
        }, @{
            Label = "Count"; Expression = { $_.Count }; Width = 10
        }, @{
            Label = "Total Size"; Expression = { $_.FormattedSize }; Width = 15
        }, @{
            Label = "Avg Size"; Expression = { $_.AverageSize }; Width = 15
        }
    }

    # Largest Files
    if ($files.Count -gt 0 -and $TopFiles -gt 0) {
        Write-Host "`nTop $TopFiles Largest Files:" -ForegroundColor Yellow
        $files | Sort-Object Length -Descending | Select-Object -First $TopFiles | ForEach-Object {
            $relativePath = $_.FullName.Replace($TargetPath, ".").Replace("\", "/")
            Write-Host "  $(Format-FileSize $_.Length)`t$relativePath"
        }
    }

    # Recently Modified Files
    if ($files.Count -gt 0 -and $TopRecentFiles -gt 0) {
        Write-Host "`nTop $TopRecentFiles Recently Modified Files:" -ForegroundColor Yellow
        $files | Sort-Object LastWriteTime -Descending | Select-Object -First $TopRecentFiles | ForEach-Object {
            $relativePath = $_.FullName.Replace($TargetPath, ".").Replace("\", "/")
            Write-Host "  $($_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))`t$relativePath"
        }
    }

    # Directory Tree
    if ($ShowTree) {
        Write-Host "`nDirectory Tree:" -ForegroundColor Yellow
        Write-Host $directoryInfo.Name
        Get-DirectoryTree -Path $TargetPath -MaxDepth $MaxDepth
    }

    # Hidden and System Files
    $hiddenFiles = $files | Where-Object { $_.Attributes -match "Hidden" }
    $systemFiles = $files | Where-Object { $_.Attributes -match "System" }

    if ($hiddenFiles.Count -gt 0 -or $systemFiles.Count -gt 0) {
        Write-Host "`nSpecial Files:" -ForegroundColor Yellow
        if ($hiddenFiles.Count -gt 0) {
            Write-Host "  Hidden Files:  $($hiddenFiles.Count)"
        }
        if ($systemFiles.Count -gt 0) {
            Write-Host "  System Files:  $($systemFiles.Count)"
        }
    }

    # Detailed File Listing (first 100 files if recursive)
    $maxDetailedFiles = if ($Recurse) { 100 } else { [int]::MaxValue }
    if ($files.Count -gt 0) {
        Write-Host "`nDetailed File Listing:" -ForegroundColor Yellow
        if ($files.Count -gt $maxDetailedFiles) {
            Write-Host "  (Showing first $maxDetailedFiles of $($files.Count) files)" -ForegroundColor Gray
        }

        $files | Select-Object -First $maxDetailedFiles | ForEach-Object {
            $relativePath = $_.FullName.Replace($TargetPath, ".").Replace("\", "/")
            Write-Host "`n  File: $relativePath" -ForegroundColor Green
            Write-Host "    Size:          $(Format-FileSize $_.Length)"
            Write-Host "    Extension:     $($_.Extension)"
            Write-Host "    Created:       $($_.CreationTime)"
            Write-Host "    Modified:      $($_.LastWriteTime)"
            Write-Host "    Accessed:      $($_.LastAccessTime)"
            Write-Host "    Attributes:    $($_.Attributes)"
            Write-Host "    Read-Only:     $($_.IsReadOnly)"
        }
    }

    Write-Host "`n" -NoNewline
    Write-Host "=" * 80 -ForegroundColor Cyan
    Write-Host ""
}

# Main execution
$outputBuffer = New-Object System.Text.StringBuilder

if ($ExportToFile) {
    if ([string]::IsNullOrEmpty($OutputPath)) {
        $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
        $OutputPath = "DirectoryAnalysis_$timestamp.txt"
    }

    # Redirect output to both console and file
    $originalOut = [Console]::Out
}

foreach ($targetPath in $Path) {
    $resolvedPath = Resolve-Path $targetPath -ErrorAction SilentlyContinue
    if ($resolvedPath) {
        Analyze-Directory -TargetPath $resolvedPath.Path
    }
    else {
        Write-Error "Cannot resolve path: $targetPath"
    }
}

# Export to file if requested
if ($ExportToFile) {
    Write-Host "Exporting analysis to: $OutputPath" -ForegroundColor Green

    # Re-run analysis and capture output
    foreach ($targetPath in $Path) {
        $resolvedPath = Resolve-Path $targetPath -ErrorAction SilentlyContinue
        if ($resolvedPath) {
            Analyze-Directory -TargetPath $resolvedPath.Path | Out-File -FilePath $OutputPath -Append -Encoding UTF8
        }
    }

    Write-Host "Analysis exported successfully!" -ForegroundColor Green
}

Write-Host "`nAnalysis complete!" -ForegroundColor Cyan
