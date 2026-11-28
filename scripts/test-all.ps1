# Build and test all configurations for Windows
# Run this script from the repository root directory

$ErrorActionPreference = "Stop"  # Exit on first error

$Presets = @(
    "windows-msvc-debug",
    "windows-msvc-release",
    "windows-clang-debug",
    "windows-clang-release"
)

$Results = @()
$AnyFailed = $false

foreach ($preset in $Presets) {
    $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $BuildStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $TestCount = 0
    $AssertionCount = 0
    $BuildTime = "n/a"
    $TestTime = "n/a"
    $TestExecutableSize = "n/a"
    $Status = "passed"

    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host "=== Building $preset ===" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor Cyan
    
    # Build everything (all test executables, examples, etc.)
    cmake --build build/$preset -j $env:NUMBER_OF_PROCESSORS
    $BuildExitCode = $LASTEXITCODE
    $BuildStopwatch.Stop()

    if ($BuildExitCode -ne 0) {
        $Status = "build failed"
        $AnyFailed = $true
    } else {
        $BuildTime = "{0:F2} s" -f $BuildStopwatch.Elapsed.TotalSeconds
        $TestExecutables = @()
        if (Test-Path -LiteralPath "build/$preset/tests" -PathType Container) {
            $TestExecutables = @(Get-ChildItem -LiteralPath "build/$preset/tests" -Recurse -File -Filter *.exe)
        }
        if ($TestExecutables.Count -gt 0) {
            $TestExecutableBytes = [long]0
            foreach ($TestExecutable in $TestExecutables) {
                $TestExecutableBytes += $TestExecutable.Length
            }
            $TestExecutableSize = "{0:F2} MiB" -f ($TestExecutableBytes / 1MB)
        } else {
            if ($Status -eq "passed") {
                $Status = "test executables unavailable"
            }
            $AnyFailed = $true
            Write-Host "Could not determine test executable sizes for $preset." -ForegroundColor Red
        }

        Write-Host ""
        Write-Host "========================================" -ForegroundColor Cyan
        Write-Host "=== Running all tests for $preset ===" -ForegroundColor Cyan
        Write-Host "========================================" -ForegroundColor Cyan

        # Retain verbose Catch2 summaries for assertion counts without flooding the console.
        $CtestLog = [System.IO.Path]::GetTempFileName()
        & ctest --test-dir "build/$preset" --output-on-failure --verbose > $CtestLog 2>&1
        $CtestExitCode = $LASTEXITCODE
        $CtestOutput = Get-Content -LiteralPath $CtestLog
        $CtestText = [string]::Join("`n", $CtestOutput)
        if ($CtestText -match 'Total Test time(?: \(real\))? =[[:space:]]*([\d.]+) sec') {
            $TestTime = "$($Matches[1]) s"
        } else {
            if ($Status -eq "passed") {
                $Status = "test time unavailable"
            }
            $AnyFailed = $true
            Write-Host "Could not read CTest total test time for $preset." -ForegroundColor Red
        }

        if ($CtestExitCode -eq 0) {
            $CtestOutput | Select-String 'tests passed|tests failed out of|Total Test time' |
                ForEach-Object { Write-Host $_.Line }
        } else {
            $Status = "tests failed"
            $AnyFailed = $true
            $CtestOutput | ForEach-Object { Write-Host $_ }
        }

        $TestCount = @($CtestOutput | Where-Object {
            $_ -match '^\s*\d+/\d+ Test #\d+:'
        }).Count
        $AssertionCount = 0
        foreach ($line in $CtestOutput) {
            if ($line -match 'All tests passed \((\d+) assertions? in') {
                $AssertionCount += [int]$Matches[1]
            } elseif ($line -match 'assertions: (\d+)') {
                $AssertionCount += [int]$Matches[1]
            }
        }
        Remove-Item -LiteralPath $CtestLog
    }

    $Stopwatch.Stop()
    $Elapsed = "{0:F2} s" -f $Stopwatch.Elapsed.TotalSeconds
    $Results += [PSCustomObject]@{
        Preset = $preset
        Tests = $TestCount
        Assertions = $AssertionCount
        TestExecutableSize = $TestExecutableSize
        BuildTime = $BuildTime
        TestTime = $TestTime
        TotalTime = $Elapsed
        Status = $Status
    }
    $StatusColor = if ($Status -eq "passed") { "Green" } else { "Red" }
    $StatusMark = if ($Status -eq "passed") { "✓" } else { "✗" }
    Write-Host "$StatusMark $preset $Status" -ForegroundColor $StatusColor
    Write-Host ""
}

Write-Host "========================================" -ForegroundColor Green
Write-Host "Test results by preset" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
$Results | Format-Table -AutoSize

if ($AnyFailed) {
    Write-Host "One or more presets failed." -ForegroundColor Red
    exit 1
}

Write-Host "All builds and tests passed!" -ForegroundColor Green
