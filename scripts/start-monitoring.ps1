# Starts secure local tunnels to Task API monitoring services through AWS Systems Manager.
# Compatible with Windows PowerShell 5.1.
# Load temporary AWS Academy credentials in this PowerShell process first:
#   . .\scripts\set-aws-credentials.ps1
# Credentials are never written to disk by this script.

[CmdletBinding()]
param(
    [switch]$NoBrowser,
    [int]$StartupTimeoutSeconds = 20
)

$ErrorActionPreference = "Stop"

$InstanceId = "i-03a8700492ab4a58b"
$AwsRegion = "us-east-1"
$ExpectedAccount = "765037422016"

# RemotePort is the port exposed by the service on EC2.
# LocalPort is the port opened on this Windows workstation.
$Tunnels = @(
    @{ Name = "Prometheus"; RemotePort = 9090; LocalPort = 9091; Url = "http://localhost:9091/-/healthy" },
    @{ Name = "Grafana";    RemotePort = 3000; LocalPort = 3301; Url = "http://localhost:3301/login" },
    @{ Name = "Jaeger";     RemotePort = 16686; LocalPort = 16686; Url = "http://localhost:16686" }
)

function Test-LocalTcpPort {
    param([int]$Port)

    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $async = $client.BeginConnect("127.0.0.1", $Port, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne(300, $false)) {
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

Write-Host ""
Write-Host "Task API - Secure Monitoring Access" -ForegroundColor Cyan
Write-Host "====================================" -ForegroundColor Cyan

# Resolve AWS CLI from PATH or the standard AWS CLI v2 installation directory.
$awsCommand = Get-Command "aws" -ErrorAction SilentlyContinue
$AwsExe = $null
if ($awsCommand) {
    $AwsExe = $awsCommand.Source
}
if ([string]::IsNullOrWhiteSpace($AwsExe)) {
    $candidate = Join-Path $env:ProgramFiles "Amazon\AWSCLIV2\aws.exe"
    if (Test-Path $candidate) { $AwsExe = $candidate }
}
if ([string]::IsNullOrWhiteSpace($AwsExe) -or -not (Test-Path $AwsExe)) {
    throw "AWS CLI v2 was not found. Install it or add its installation directory to PATH."
}

# Resolve Session Manager plugin and make it discoverable by AWS CLI child processes.
$pluginCommand = Get-Command "session-manager-plugin" -ErrorAction SilentlyContinue
$PluginExe = $null
if ($pluginCommand) {
    $PluginExe = $pluginCommand.Source
}
if ([string]::IsNullOrWhiteSpace($PluginExe)) {
    $candidate = Join-Path $env:ProgramFiles "Amazon\SessionManagerPlugin\bin\session-manager-plugin.exe"
    if (Test-Path $candidate) { $PluginExe = $candidate }
}
if ([string]::IsNullOrWhiteSpace($PluginExe) -or -not (Test-Path $PluginExe)) {
    throw "Session Manager plugin was not found. Install it or add its installation directory to PATH."
}
$pluginDirectory = Split-Path -Parent $PluginExe
if (($env:Path -split ";") -notcontains $pluginDirectory) {
    $env:Path = "$pluginDirectory;$env:Path"
}

if ([string]::IsNullOrWhiteSpace($env:AWS_ACCESS_KEY_ID) -or
    [string]::IsNullOrWhiteSpace($env:AWS_SECRET_ACCESS_KEY) -or
    [string]::IsNullOrWhiteSpace($env:AWS_SESSION_TOKEN)) {
    throw "AWS Academy temporary credentials are missing. Run . .\scripts\set-aws-credentials.ps1 in this PowerShell window."
}
if ($env:AWS_SECRET_ACCESS_KEY -ne $env:AWS_SECRET_ACCESS_KEY.Trim() -or
    $env:AWS_SESSION_TOKEN -ne $env:AWS_SESSION_TOKEN.Trim()) {
    throw "AWS secret key or session token contains leading/trailing whitespace. Reload credentials carefully."
}

# Avoid confusing an already-running manual tunnel with a newly launched session.
$occupied = @($Tunnels | Where-Object { Test-LocalTcpPort -Port $_.LocalPort })
if ($occupied.Count -gt 0) {
    $ports = ($occupied | ForEach-Object { "$($_.Name) (local port $($_.LocalPort))" }) -join ", "
    throw "These local tunnel ports are already in use: $ports. Stop existing manual SSM sessions, then retry."
}

Write-Host "[1/3] Checking AWS identity..." -ForegroundColor Yellow
$account = & $AwsExe sts get-caller-identity --query Account --output text --region $AwsRegion
if ($LASTEXITCODE -ne 0) {
    throw "AWS authentication failed. Refresh your AWS Academy credentials and try again."
}
if ($account.Trim() -ne $ExpectedAccount) {
    throw "Authenticated AWS account '$account' is not the expected Learner Lab account '$ExpectedAccount'."
}
Write-Host "      Authenticated to AWS Academy account $account." -ForegroundColor Green

Write-Host "[2/3] Starting SSM port-forwarding sessions..." -ForegroundColor Yellow
$started = @()
foreach ($tunnel in $Tunnels) {
    $parameterFile = Join-Path $env:TEMP ("task-api-ssm-{0}.json" -f $tunnel.LocalPort)
    $parameters = @{
        portNumber = @([string]$tunnel.RemotePort)
        localPortNumber = @([string]$tunnel.LocalPort)
    } | ConvertTo-Json -Compress

    Set-Content -Path $parameterFile -Value $parameters -Encoding ASCII
    $parameterUri = "file://" + ($parameterFile -replace "\\", "/")

    $arguments = @(
        "ssm", "start-session",
        "--target", $InstanceId,
        "--document-name", "AWS-StartPortForwardingSession",
        "--parameters", $parameterUri,
        "--region", $AwsRegion
    )

    $process = Start-Process -FilePath $AwsExe -ArgumentList $arguments -PassThru
    $started += [PSCustomObject]@{
        Name = $tunnel.Name
        RemotePort = $tunnel.RemotePort
        LocalPort = $tunnel.LocalPort
        Url = $tunnel.Url
        Process = $process
    }
    Write-Host ("      Started {0}: EC2 {1} -> localhost {2} (PID {3})." -f $tunnel.Name, $tunnel.RemotePort, $tunnel.LocalPort, $process.Id)
}

# Wait for each local forwarding socket to become available, or report early process exits.
$deadline = (Get-Date).AddSeconds($StartupTimeoutSeconds)
$pending = @($started)
while ($pending.Count -gt 0 -and (Get-Date) -lt $deadline) {
    $nextPending = @()
    foreach ($entry in $pending) {
        $entry.Process.Refresh()
        if ($entry.Process.HasExited) {
            throw "The $($entry.Name) SSM process exited before its local port became available. Check its AWS CLI window for the exact error."
        }
        if (-not (Test-LocalTcpPort -Port $entry.LocalPort)) {
            $nextPending += $entry
        }
    }
    $pending = $nextPending
    if ($pending.Count -gt 0) { Start-Sleep -Milliseconds 500 }
}

if ($pending.Count -gt 0) {
    $names = ($pending | ForEach-Object { "$($_.Name):$($_.LocalPort)" }) -join ", "
    throw "Timed out waiting for local tunnel ports: $names. Check the AWS CLI session windows."
}

Write-Host "[3/3] All three local tunnel ports are accepting connections." -ForegroundColor Green
Write-Host ""
Write-Host "Keep all three AWS CLI session windows open while using the dashboards." -ForegroundColor Yellow
foreach ($tunnel in $Tunnels) {
    $displayUrl = $tunnel.Url -replace "/-\/healthy$","" -replace "/login$",""
    Write-Host ("  {0,-11} {1}" -f ($tunnel.Name + ":"), $displayUrl) -ForegroundColor Cyan
    if (-not $NoBrowser) {
        Start-Process $displayUrl
    }
}
Write-Host ""
Write-Host "To stop access, close the three AWS CLI session windows (or press Ctrl+C in each)." -ForegroundColor Gray
