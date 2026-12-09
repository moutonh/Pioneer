Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class MT4Win {
    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
}
"@ -ErrorAction SilentlyContinue

# ==================== USER CONFIGURATION ====================
$Symbols       = @("EURGBP", "USDCAD")   # <-- Specify ONLY pairs with ready history @("EURGBP", "USDCAD")
$Timeframe     = 30                      # 30 = M30, 60 = H1
$StartYear     = 2011                    # First year to export
$EndYear       = 2026                    # Final year to export
$ChunkYears    = 2                       # Export 2 years at a time
# Paths (Update these to match your Pepperstone MT4 installation)
$TerminalExe   = "C:\Program Files (x86)\FX Neo MT4 Terminal\terminal.exe"
$DataFolder    = "$env:APPDATA\MetaQuotes\Terminal\BBCA055F20E2835838EAB4606E5A2A7E"
$CommonFiles   = "$env:APPDATA\MetaQuotes\Terminal\Common\Files"
$WorkDir       = "C:\TopDog_Auto"
# Exact file names (without extension)
$BaseTemplate  = "TopDog_AutoBase"
$IndicatorName = "TOPDOG_-_COMBO_-_CherryTrigv7_7_SetupExport_DateRange_auto"
$EAName        = "Money Management Strategies\TopDog_Preflight_v4"
$TestSpread    = 2                      # Fixed spread in points (12 = 1.2 pips)
# ============================================================
$TemplatesDir  = Join-Path $DataFolder "templates"
$BaseTplPath   = Join-Path $TemplatesDir "$BaseTemplate.tpl"
$RunTplName    = "TopDog_BatchRun"
$RunTplPath    = Join-Path $TemplatesDir "$RunTplName.tpl"
$StartupIni    = Join-Path $WorkDir "startup_export.ini"
$TesterIni     = Join-Path $WorkDir "tester_run.ini"
$ReportsDir    = Join-Path $WorkDir "Reports"
New-Item -ItemType Directory -Force -Path $ReportsDir | Out-Null

$Epoch = [DateTimeOffset]::new(1970, 1, 1, 0, 0, 0, [TimeSpan]::Zero)

function Stop-MT4 {
    Get-Process -Name "terminal" -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
}

function Show-NewMT4Logs {
    param(
        [string]$LogDir,
        [ref]$LastLineCount,
        [datetime]$SinceTime
    )
    $todayStr = Get-Date -Format "yyyyMMdd"
    $logFile  = Join-Path $LogDir "$todayStr.log"
    if (-not (Test-Path $logFile)) { return }
    # Only read logs written during/after this stage launched
    $lines = Get-Content -Path $logFile -ErrorAction SilentlyContinue
    if (-not $lines) { return }
    $total = $lines.Count
    if ($total -gt $LastLineCount.Value) {
        $newLines = $lines[$LastLineCount.Value..($total - 1)]
        foreach ($ln in $newLines) {
            if ($ln -match "CherryTrig|WINDOW|EXPORT|stage |initialized|loaded|ERROR|FAILED|NOTHING CALCULATED") {
                Write-Host "    [MT4] $ln" -ForegroundColor Gray
            }
        }
        $LastLineCount.Value = $total
    }
}

function Get-CurrentLogLineCount {
    param([string]$LogDir)
    $todayStr = Get-Date -Format "yyyyMMdd"
    $logFile  = Join-Path $LogDir "$todayStr.log"
    if (Test-Path $logFile) {
        return @(Get-Content -Path $logFile -ErrorAction SilentlyContinue).Count
    }
    return 0
}

foreach ($Sym in $Symbols) {
    Write-Host "`n==========================================" -ForegroundColor Cyan
    Write-Host "STARTING PAIR: $Sym (M$Timeframe)" -ForegroundColor Cyan
    Write-Host "==========================================" -ForegroundColor Cyan

    # 1. Loop through 2-year chunks for the indicator export
    for ($y = $StartYear; $y -le $EndYear; $y += $ChunkYears) {
        $yEnd    = [Math]::Min($y + $ChunkYears - 1, $EndYear)
        $fromStr = "$y.01.01 00:00"
        $toStr   = "$yEnd.12.31 23:59"

        # Convert dates to Unix epoch timestamps (seconds since 1970-01-01 UTC) as required by MT4 .tpl files
        $fromUnix = [int64]([DateTimeOffset]::new($y, 1, 1, 0, 0, 0, [TimeSpan]::Zero) - $Epoch).TotalSeconds
        $toUnix   = [int64]([DateTimeOffset]::new($yEnd, 12, 31, 23, 59, 0, [TimeSpan]::Zero) - $Epoch).TotalSeconds

        # Skip if this specific chunk exists in Common\Files OR Common\Files\Archive (never match multi-year merged files)
        $ArchiveDir = Join-Path $CommonFiles "Archive"
        $existing = Get-ChildItem -Path $CommonFiles, $ArchiveDir -Filter "TopDog_SETUP_MT_Stoc_${Sym}_${Timeframe}_${y}*_${yEnd}*.bin" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($existing) {
            if ($existing.DirectoryName -eq $ArchiveDir) {
                Copy-Item -Path $existing.FullName -Destination (Join-Path $CommonFiles $existing.Name) -Force
            }
            Write-Host "  [SKIP] Chunk $y-$yEnd already exists: $($existing.Name)" -ForegroundColor DarkGray
            continue
        }

        Write-Host "  [EXPORT] Generating $Sym $fromStr ($fromUnix) -> $toStr ($toUnix) ..." -ForegroundColor Yellow

        # Inject updated indicator version name and Unix timestamps into the template
        $tplText = Get-Content -Path $BaseTplPath -Raw
        $tplText = $tplText -replace "(?m)^name=TOPDOG_-_COMBO_-_CherryTrigv7.*?\r?$", "name=$IndicatorName" 
        if ($tplText -match "(?m)^InpExportFrom=") {
            $tplText = $tplText -replace "(?m)^InpExportFrom=.*?\r?$", "InpExportFrom=$fromUnix"
        } else {
            $tplText = $tplText -replace "(?m)^<inputs>\r?$", "<inputs>`r`nInpExportFrom=$fromUnix"
        }

        if ($tplText -match "(?m)^InpExportTo=") {
            $tplText = $tplText -replace "(?m)^InpExportTo=.*?\r?$", "InpExportTo=$toUnix"
        } else {
            $tplText = $tplText -replace "(?m)^<inputs>\r?$", "<inputs>`r`nInpExportTo=$toUnix"
        }
        Set-Content -Path $RunTplPath -Value $tplText -Encoding ASCII

        # Ensure a completely empty profile so MT4 never restores old charts with stale inputs
        $CleanProfileName = "TopDog_Clean"
        $CleanProfileDir  = Join-Path $DataFolder "profiles\$CleanProfileName"
        if (Test-Path $CleanProfileDir) {
            Remove-Item -Path "$CleanProfileDir\*" -Force -ErrorAction SilentlyContinue
        } else {
            New-Item -ItemType Directory -Force -Path $CleanProfileDir | Out-Null
        }

        # Write MT4 startup INI to open the chart and apply the template automatically
        $iniBody = @"
[Charts]
Profile=$CleanProfileName
Symbol=$Sym
Period=M$Timeframe
Template=$RunTplName.tpl
"@
        Set-Content -Path $StartupIni -Value $iniBody -Encoding ASCII

        # Snapshot existing .bin files and track launch time (to detect newly built *_W<TF>.hst offline files)
        $beforeFiles = @(Get-ChildItem -Path $CommonFiles -Filter "TopDog_SETUP_MT_Stoc_${Sym}_${Timeframe}_*.bin" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
        $launchTime  = Get-Date
        $winSym      = "${Sym}_W"
        $winHstName  = "${winSym}${Timeframe}.hst"

        # Remove any stale *_W<TF>.hst before launching so we can cleanly detect when the indicator writes the fresh one
        Get-ChildItem -Path (Join-Path $DataFolder "history") -Recurse -Filter $winHstName -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue

        $MqlLogDir  = Join-Path $DataFolder "MQL4\Logs"
        $logCursor  = Get-CurrentLogLineCount -LogDir $MqlLogDir

        Stop-MT4
        Write-Host "  [STAGE A] Launching MT4 on $Sym (M$Timeframe) to build offline window or export directly..." -ForegroundColor Yellow
        $proc = Start-Process -FilePath $TerminalExe -ArgumentList "`"$StartupIni`"" -WindowStyle Normal -PassThru

        # Wait until either:
        #  (a) a new .bin file appears directly (recent date range), OR
        #  (b) the indicator writes <SYMBOL>_W<TF>.hst for Window Mode (historical date range)
        $deadline    = (Get-Date).AddMinutes(45)
        $stageAStart = Get-Date
        $lastBeatA   = $stageAStart
        $newBin      = $null
        $builtWinHst = $false

        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 3
            Show-NewMT4Logs -LogDir $MqlLogDir -LastLineCount ([ref]$logCursor) -SinceTime $stageAStart

            # Print a heartbeat every 30s so you always see elapsed time & CPU activity
            if (((Get-Date) - $lastBeatA).TotalSeconds -ge 30) {
                $elapsed = [int]((Get-Date) - $stageAStart).TotalSeconds
                $cpuSec  = if (-not $proc.HasExited) { [math]::Round($proc.CPU, 1) } else { 0 }
                Write-Host "    ... Stage A running (${elapsed}s elapsed, MT4 CPU: ${cpuSec}s)" -ForegroundColor DarkCyan
                $lastBeatA = Get-Date
            }

            # Check if .bin was exported directly
            $currentFiles = Get-ChildItem -Path $CommonFiles -Filter "TopDog_SETUP_MT_Stoc_${Sym}_${Timeframe}_*.bin" -ErrorAction SilentlyContinue
            foreach ($f in $currentFiles) {
                if ($beforeFiles -notcontains $f.Name -and $f.Length -gt 60) {
                    Start-Sleep -Seconds 3 # Ensure FileMove completed
                    $newBin = $f.Name
                    break
                }
            }
            if ($newBin) { break }

            # Check if Window Mode wrote <SYMBOL>_W<TF>.hst (wait until file size stabilizes)
            $hstFile = Get-ChildItem -Path (Join-Path $DataFolder "history") -Recurse -Filter $winHstName -ErrorAction SilentlyContinue |
                       Where-Object { $_.LastWriteTime -ge $launchTime -and $_.Length -gt 148 } |
                       Select-Object -First 1
            if ($hstFile) {
                $sz1 = $hstFile.Length
                Start-Sleep -Seconds 3
                $hstFile.Refresh()
                if ($hstFile.Length -eq $sz1) {
                    $builtWinHst = $true
                    Write-Host "  [STAGE A DONE] Offline history $winHstName created ($([math]::Round($sz1 / 1KB, 1)) KB)." -ForegroundColor Green
                    break
                }
            }

            if ($proc.HasExited) {
                Write-Host "  [WARN] MT4 exited during Stage A." -ForegroundColor Red
                break
            }
        }
        Stop-MT4

        # Stage B (Window Mode): Seed an offline chart01.chr inside TopDog_Clean with continuous wake-up & 60s stall auto-retry
        if (-not $newBin -and $builtWinHst) {
            for ($attempt = 1; $attempt -le 3 -and -not $newBin; $attempt++) {
                Write-Host "  [STAGE B] Launching MT4 on offline chart $winSym (M$Timeframe) [Attempt $attempt/3]..." -ForegroundColor Cyan

                if (Test-Path $CleanProfileDir) {
                    Remove-Item -Path "$CleanProfileDir\*" -Force -ErrorAction SilentlyContinue
                }

                # Build chart01.chr by injecting symbol, period, and offline=1 into the TopDog_BatchRun.tpl content
                $chrText = Get-Content -Path $RunTplPath -Raw
                $chrText = $chrText -replace "(?m)^symbol=.*?\r?$", "symbol=$winSym"
                $chrText = $chrText -replace "(?m)^period=.*?\r?$", "period=$Timeframe"
                if ($chrText -notmatch "(?m)^symbol=") {
                    $chrText = $chrText -replace "(?m)^<chart>\r?$", "<chart>`r`nsymbol=$winSym`r`nperiod=$Timeframe`r`noffline=1"
                } elseif ($chrText -notmatch "(?m)^offline=") {
                    $chrText = $chrText -replace "(?m)^period=$Timeframe\r?$", "period=$Timeframe`r`noffline=1"
                }
                Set-Content -Path (Join-Path $CleanProfileDir "chart01.chr") -Value $chrText -Encoding ASCII

                $winIniBody = @"
[Charts]
Profile=$CleanProfileName
"@
                Set-Content -Path $StartupIni -Value $winIniBody -Encoding ASCII

                $logCursor2  = Get-CurrentLogLineCount -LogDir $MqlLogDir
                $stageBStart = Get-Date
                $lastBeatB   = $stageBStart
                $lastWakeB   = $stageBStart

                Stop-MT4
                $proc2     = Start-Process -FilePath $TerminalExe -ArgumentList "`"$StartupIni`"" -WindowStyle Normal -PassThru
                $deadline2 = (Get-Date).AddMinutes(28)

                while ((Get-Date) -lt $deadline2) {
                    Start-Sleep -Seconds 3
                    Show-NewMT4Logs -LogDir $MqlLogDir -LastLineCount ([ref]$logCursor2) -SinceTime $stageBStart

                    $elapsedB = [int]((Get-Date) - $stageBStart).TotalSeconds
                    $cpuSecB  = if (-not $proc2.HasExited) { [math]::Round($proc2.CPU, 1) } else { 0 }

                    # Continuously send Chart Refresh (33324) every 10s while CPU indicates indicator has not started calculating yet
                    if ($elapsedB -ge 6 -and $cpuSecB -lt ($elapsedB * 0.5) -and ((Get-Date) - $lastWakeB).TotalSeconds -ge 10) {
                        $proc2.Refresh()
                        if ($proc2.MainWindowHandle -ne [IntPtr]::Zero) {
                            [MT4Win]::PostMessage($proc2.MainWindowHandle, 0x0111, [IntPtr]33324, [IntPtr]0) | Out-Null
                            Write-Host "    [WAKE] Sent Chart Refresh (33324) at ${elapsedB}s (CPU: ${cpuSecB}s)..." -ForegroundColor DarkYellow
                        }
                        $lastWakeB = Get-Date
                    }

                    # Fast stall recovery: if CPU is still < 18s after 60s elapsed, abort and retry immediately instead of waiting 45 min
                    if ($elapsedB -ge 60 -and $cpuSecB -lt 18) {
                        Write-Host "    [STALL] Offline chart idle at ${elapsedB}s (CPU: ${cpuSecB}s) - restarting Stage B immediately..." -ForegroundColor Red
                        break
                    }

                    if (((Get-Date) - $lastBeatB).TotalSeconds -ge 30) {
                        Write-Host "    ... Stage B calculating $winSym (${elapsedB}s elapsed, MT4 CPU: ${cpuSecB}s)" -ForegroundColor DarkCyan
                        $lastBeatB = Get-Date
                    }

                    $currentFiles = Get-ChildItem -Path $CommonFiles -Filter "TopDog_SETUP_MT_Stoc_${Sym}_${Timeframe}_*.bin" -ErrorAction SilentlyContinue
                    foreach ($f in $currentFiles) {
                        if ($beforeFiles -notcontains $f.Name -and $f.Length -gt 60) {
                            Start-Sleep -Seconds 3
                            $newBin = $f.Name
                            break
                        }
                    }
                    if ($newBin) { break }
                    if ($proc2.HasExited) {
                        Write-Host "  [WARN] MT4 exited early during Stage B window export." -ForegroundColor Red
                        break
                    }
                }
                Stop-MT4
            }
        }
        if ($newBin) {
            Write-Host "  [OK] Exported $newBin" -ForegroundColor Green
        } else {
            Write-Host "  [WARN] Timed out or no file produced for $Sym $y-$yEnd. Check history data!" -ForegroundColor Red
        }
    }

    # 2. Merge all 2-year chunks into one single master .bin file
    Write-Host "  [MERGE] Combining all $Sym chunks into master .bin file..." -ForegroundColor Yellow
    python "$WorkDir\merge_bins.py" "$CommonFiles" "$Sym" "$Timeframe"

    # 3. Run the Strategy Tester backtest automatically at full speed (Visual Mode OFF)
    Write-Host "  [BACKTEST] Running Strategy Tester for $Sym (Full Speed / Non-Visual)..." -ForegroundColor Yellow

    # Clear TopDog_Clean profile before backtest so MT4 does not load leftover indicator charts
    $CleanProfileName = "TopDog_Clean"
    $CleanProfileDir  = Join-Path $DataFolder "profiles\$CleanProfileName"
    if (Test-Path $CleanProfileDir) {
        Remove-Item -Path "$CleanProfileDir\*" -Force -ErrorAction SilentlyContinue
    } else {
        New-Item -ItemType Directory -Force -Path $CleanProfileDir | Out-Null
    }

    $mt4ReportsDir = Join-Path $DataFolder "Reports"
    New-Item -ItemType Directory -Force -Path $mt4ReportsDir | Out-Null

    $reportFileName = "${Sym}_M${Timeframe}_15Yr_Report.htm"
    $reportRel      = "Reports\$reportFileName"
    $srcReport      = Join-Path $mt4ReportsDir $reportFileName
    $dstReport      = Join-Path $ReportsDir $reportFileName

    # Remove any accidental directory matching the report filename before running Strategy Tester
    if (Test-Path $srcReport -PathType Container) { Remove-Item -Path $srcReport -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path $dstReport -PathType Container) { Remove-Item -Path $dstReport -Recurse -Force -ErrorAction SilentlyContinue }

    $testerBody = @"
[Charts]
Profile=$CleanProfileName

[Tester]
TestExpert=$EAName
TestSymbol=$Sym
TestPeriod=M$Timeframe
TestModel=2
TestSpread=$TestSpread
TestOptimization=false
TestDateEnable=true
TestFromDate=$StartYear.01.01
TestToDate=$EndYear.12.31
TestVisual=false
TestReport=$reportRel
TestReplaceReport=true
TestShutdownTerminal=true
"@
    Set-Content -Path $TesterIni -Value $testerBody -Encoding ASCII
    Stop-MT4
    Start-Process -FilePath $TerminalExe -ArgumentList "`"$TesterIni`"" -WindowStyle Normal -Wait

    # Copy report (and equity curve .gif if present) from MT4 Data Folder to C:\TopDog_Auto\Reports
    if (Test-Path $srcReport -PathType Leaf) {
        Copy-Item -Path $srcReport -Destination $dstReport -Force
        $srcGif = $srcReport -replace '\.htm$', '.gif'
        if (Test-Path $srcGif -PathType Leaf) {
            Copy-Item -Path $srcGif -Destination ($dstReport -replace '\.htm$', '.gif') -Force
        }
        Write-Host "  [DONE] Report saved to $dstReport" -ForegroundColor Green
    } else {
        Write-Host "  [WARN] Report file not found at $srcReport after Strategy Tester exited." -ForegroundColor Red
    }
}

Write-Host "`nALL SPECIFIED PAIRS COMPLETED!" -ForegroundColor Cyan
Read-Host "Press Enter to close this window"
