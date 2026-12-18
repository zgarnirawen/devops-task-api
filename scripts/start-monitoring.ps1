
# Task API - Secure Monitoring Access through AWS Systems Manager
# Compatible with Windows PowerShell 5.1.

[CmdletBinding()]
param(
    [switch]$NoBrowser,
    [ValidateRange(5, 300)]
    [int]$StartupTimeoutSeconds = 30,
    [ValidateRange(5, 300)]
    [int]$HealthCheckTimeoutSeconds = 45,
    [ValidateRange(1, 30)]
    [int]$HealthCheckIntervalSeconds = 2
)

$ErrorActionPreference = "Stop"

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

$InstanceId = "i-03a8700492ab4a58b"
$AwsRegion = "us-east-1"
$ExpectedAccount = "765037422016"

$Tunnels = @(
    @{
        Name = "Prometheus"
        RemotePort = 9091
        LocalPort = 9091
        HealthUrl = "http://localhost:9091/-/healthy"
        DashboardUrl = "http://localhost:9091"
    },
    @{
        Name = "Grafana"
        RemotePort = 3301
        LocalPort = 3301
        HealthUrl = "http://localhost:3301/login"
        DashboardUrl = "http://localhost:3301"
    },
    @{
        Name = "Jaeger"
        RemotePort = 16686
        LocalPort = 16686
        HealthUrl = "http://localhost:16686"
        DashboardUrl = "http://localhost:16686"
    }
)

$Results = @()
$Started = @()
$ExecutionFailed = $false
# ------------------------------------------------------------
# Helper functions
# ------------------------------------------------------------

function Write-Section {
    param([string]$Message)

    Write-Host ""
    Write-Host $Message -ForegroundColor Cyan
    Write-Host ("-" * $Message.Length) -ForegroundColor Cyan
}

function Add-Result {
    param(
        [string]$Name,
        [bool]$Success,
        [string]$Details
    )

    $script:Results += [PSCustomObject]@{
        Name = $Name
        Success = $Success
        Details = $Details
    }

    if ($Success) {
        Write-Host "  [OK] $Name - $Details" -ForegroundColor Green
    }
    else {
        Write-Host "  [FAIL] $Name - $Details" -ForegroundColor Red
    }
}

function Test-LocalTcpPort {
    param([int]$Port)

    $client = New-Object System.Net.Sockets.TcpClient

    try {
        $async = $client.BeginConnect(
            "127.0.0.1", $Port, $null, $null
        )

        if (-not $async.AsyncWaitHandle.WaitOne(500, $false)) {
            return $false
        }

        $client.EndConnect($async)
        return $true
    }
    catch {
        return $false
    }
    finally {
        $client.Close()
    }
}

function Test-HttpHealth {
    param(
        [string]$Url,
        [int]$TimeoutSeconds
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $lastError = "No response received."

    while ((Get-Date) -lt $deadline) {
        try {
            $response = Invoke-WebRequest `
                -Uri $Url `
                -UseBasicParsing `
                -TimeoutSec 5

            if ($response.StatusCode -eq 200) {
                return @{
                    Success = $true
                    Details = "HTTP $($response.StatusCode)"
                }
            }

            $lastError = "HTTP $($response.StatusCode)"
        }
        catch {
            $lastError = $_.Exception.Message
        }

        Start-Sleep -Seconds $HealthCheckIntervalSeconds
    }

    return @{
        Success = $false
        Details = $lastError
    }
}

# ------------------------------------------------------------
# Header
# ------------------------------------------------------------

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "   TASK API - SECURE MONITORING ACCESS" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan

try {

    # --------------------------------------------------------
    # 1. Prerequisites
    # --------------------------------------------------------

    Write-Section "[1/7] Checking prerequisites"

    $awsCommand = Get-Command "aws" -ErrorAction SilentlyContinue
    $AwsExe = $null

    if ($awsCommand -and $awsCommand.CommandType -eq "Application") {
        $AwsExe = $awsCommand.Source
    }

    if ([string]::IsNullOrWhiteSpace($AwsExe)) {
        $candidate = Join-Path $env:ProgramFiles "Amazon\AWSCLIV2\aws.exe"

        if (Test-Path $candidate) {
            $AwsExe = $candidate
        }
    }

    if ([string]::IsNullOrWhiteSpace($AwsExe) -or
        -not (Test-Path $AwsExe)) {
        throw "AWS CLI v2 not found."
    }

    $awsVersion = & $AwsExe --version 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "AWS CLI could not execute."
    }

    Add-Result "AWS CLI" $true "$awsVersion"

    $pluginCommand = Get-Command "session-manager-plugin" `
        -ErrorAction SilentlyContinue

    $PluginExe = $null

    if ($pluginCommand -and
        $pluginCommand.CommandType -eq "Application") {
        $PluginExe = $pluginCommand.Source
    }

    if ([string]::IsNullOrWhiteSpace($PluginExe)) {
        $candidate = Join-Path $env:ProgramFiles `
            "Amazon\SessionManagerPlugin\bin\session-manager-plugin.exe"

        if (Test-Path $candidate) {
            $PluginExe = $candidate
        }
    }

    if ([string]::IsNullOrWhiteSpace($PluginExe) -or
        -not (Test-Path $PluginExe)) {
        throw "AWS Session Manager Plugin not found."
    }

    $pluginDirectory = Split-Path -Parent $PluginExe

    if (($env:Path -split ";") -notcontains $pluginDirectory) {
        $env:Path = "$pluginDirectory;$env:Path"
    }

    Add-Result "Session Manager Plugin" $true $PluginExe

    # --------------------------------------------------------
    # 2. AWS credentials and identity
    # --------------------------------------------------------

    Write-Section "[2/7] Checking AWS credentials"

    if ([string]::IsNullOrWhiteSpace($env:AWS_ACCESS_KEY_ID) -or
        [string]::IsNullOrWhiteSpace($env:AWS_SECRET_ACCESS_KEY) -or
        [string]::IsNullOrWhiteSpace($env:AWS_SESSION_TOKEN)) {

        throw "AWS Academy credentials missing. Run . .\scripts\set-aws-credentials.ps1 first."
    }

    if ($env:AWS_SECRET_ACCESS_KEY -ne
        $env:AWS_SECRET_ACCESS_KEY.Trim() -or
        $env:AWS_SESSION_TOKEN -ne $env:AWS_SESSION_TOKEN.Trim()) {

        throw "AWS credentials contain leading or trailing whitespace."
    }

    $accountOutput = & $AwsExe sts get-caller-identity `
        --query Account `
        --output text `
        --region $AwsRegion 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "AWS authentication failed: $accountOutput"
    }

    $account = "$accountOutput".Trim()

    if ($account -ne $ExpectedAccount) {
        throw "Unexpected AWS account: $account"
    }

    Add-Result "AWS authentication" $true "Account $account"

    # --------------------------------------------------------
    # 3. EC2 SSM availability
    # --------------------------------------------------------

    Write-Section "[3/7] Checking EC2 SSM availability"

    $ssmOutput = & $AwsExe ssm describe-instance-information `
        --filters "Key=InstanceIds,Values=$InstanceId" `
        --query "InstanceInformationList[0].PingStatus" `
        --output text `
        --region $AwsRegion 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "Could not query EC2 SSM status: $ssmOutput"
    }

    $ssmStatus = "$ssmOutput".Trim()

    if ($ssmStatus -ne "Online") {
        throw "EC2 instance $InstanceId is not Online. Status: $ssmStatus"
    }

    Add-Result "EC2 SSM status" $true "Instance $InstanceId is Online"

    # --------------------------------------------------------
    # 4. Local port availability
    # --------------------------------------------------------

    Write-Section "[4/7] Checking local ports"

    $occupied = @(
        $Tunnels | Where-Object {
            Test-LocalTcpPort -Port $_.LocalPort
        }
    )

    if ($occupied.Count -gt 0) {
        $ports = (
            $occupied | ForEach-Object {
                "$($_.Name) (port $($_.LocalPort))"
            }
        ) -join ", "

        throw "Local ports already occupied: $ports. Stop existing sessions or services."
    }

    Add-Result "Local ports" $true "9091, 3301 and 16686 are available"

    # --------------------------------------------------------
    # 5. Start SSM tunnels
    # --------------------------------------------------------

    Write-Section "[5/7] Starting SSM tunnels"

    foreach ($tunnel in $Tunnels) {

        $parameterFile = Join-Path $env:TEMP `
            ("task-api-ssm-{0}.json" -f $tunnel.LocalPort)

        $parameters = @{
            portNumber = @([string]$tunnel.RemotePort)
            localPortNumber = @([string]$tunnel.LocalPort)
        } | ConvertTo-Json -Compress

        Set-Content -Path $parameterFile `
            -Value $parameters `
            -Encoding ASCII

        $parameterUri = "file://" + ($parameterFile -replace "\\", "/")

        $arguments = @(
            "ssm",
            "start-session",
            "--target", $InstanceId,
            "--document-name", "AWS-StartPortForwardingSession",
            "--parameters", $parameterUri,
            "--region", $AwsRegion
        )

        $process = Start-Process `
            -FilePath $AwsExe `
            -ArgumentList $arguments `
            -PassThru

        $Started += [PSCustomObject]@{
            Name = $tunnel.Name
            RemotePort = $tunnel.RemotePort
            LocalPort = $tunnel.LocalPort
            DashboardUrl = $tunnel.DashboardUrl
            Process = $process
        }

        Write-Host (
            "  Started {0}: EC2:{1} -> localhost:{2} (PID {3})" -f
            $tunnel.Name,
            $tunnel.RemotePort,
            $tunnel.LocalPort,
            $process.Id
        ) -ForegroundColor Green
    }

    # --------------------------------------------------------
    # 6. Wait for tunnel sockets
    # --------------------------------------------------------

    Write-Section "[6/7] Waiting for tunnel connections"

    $deadline = (Get-Date).AddSeconds($StartupTimeoutSeconds)
    $pending = @($Started)

    while ($pending.Count -gt 0 -and (Get-Date) -lt $deadline) {

        $nextPending = @()

        foreach ($entry in $pending) {

            $entry.Process.Refresh()

            if ($entry.Process.HasExited) {
                throw "$($entry.Name) SSM process exited unexpectedly. Inspect its session window."
            }

            if (-not (Test-LocalTcpPort -Port $entry.LocalPort)) {
                $nextPending += $entry
            }
        }

        $pending = $nextPending

        if ($pending.Count -gt 0) {
            Start-Sleep -Milliseconds 500
        }
    }

    if ($pending.Count -gt 0) {
        $names = (
            $pending | ForEach-Object {
                "$($_.Name):$($_.LocalPort)"
            }
        ) -join ", "

        throw "Tunnel startup timed out: $names"
    }

    Add-Result "SSM tunnel startup" $true "All three local ports accept connections"

    # --------------------------------------------------------
    # 7. HTTP health checks
    # --------------------------------------------------------

    Write-Section "[7/7] HTTP health checks"

    foreach ($tunnel in $Tunnels) {

        Write-Host "  Testing $($tunnel.Name)..." -ForegroundColor Yellow

        $health = Test-HttpHealth `
            -Url $tunnel.HealthUrl `
            -TimeoutSeconds $HealthCheckTimeoutSeconds

        Add-Result `
            "$($tunnel.Name) HTTP" `
            $health.Success `
            $health.Details
    }

}
catch {
    $ExecutionFailed = $true

    Write-Host ""
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
}

# ------------------------------------------------------------
# Final report
# ------------------------------------------------------------

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "       MONITORING VALIDATION REPORT" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan

foreach ($result in $Results) {

    if ($result.Success) {
        Write-Host (
            "  [OK]   {0,-25} {1}" -f
            $result.Name, $result.Details
        ) -ForegroundColor Green
    }
    else {
        Write-Host (
            "  [FAIL] {0,-25} {1}" -f
            $result.Name, $result.Details
        ) -ForegroundColor Red
    }
}

$failed = @($Results | Where-Object { -not $_.Success })

Write-Host ""
Write-Host "--------------------------------------------"

if ($ExecutionFailed -or $Results.Count -eq 0 -or $failed.Count -gt 0) {

    Write-Host "MONITORING VALIDATION FAILED." -ForegroundColor Red
    Write-Host "Review the error above before retrying." -ForegroundColor Yellow
    Write-Host "Any already-started SSM sessions have been left open for diagnosis." -ForegroundColor Yellow

    return
}

Write-Host "ALL MONITORING SERVICES ARE HEALTHY." -ForegroundColor Green

Write-Host ""
Write-Host "Dashboard URLs:" -ForegroundColor Cyan

foreach ($tunnel in $Tunnels) {
    Write-Host "  $($tunnel.Name): $($tunnel.DashboardUrl)"
}

if (-not $NoBrowser) {
    foreach ($tunnel in $Tunnels) {
        Start-Process $tunnel.DashboardUrl
    }
}

Write-Host ""
Write-Host "Keep all three SSM session windows open." -ForegroundColor Yellow
Write-Host "To stop access, press Ctrl+C in each session window." -ForegroundColor Gray
