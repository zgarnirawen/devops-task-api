# Starts secure local tunnels to the Task API monitoring services through AWS Systems Manager.
# Run from Windows PowerShell 5.1. AWS Academy temporary credentials must already be
# available in this PowerShell process via AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY,
# and AWS_SESSION_TOKEN. Credentials are never stored by this script.

[CmdletBinding()]
param(
    [switch]$NoBrowser
)

$ErrorActionPreference = "Stop"

$InstanceId = "i-03a8700492ab4a58b"
$AwsRegion = "us-east-1"
$ExpectedAccount = "765037422016"

$Tunnels = @(
    @{ Name = "Prometheus"; Port = 9091; Url = "http://localhost:9091" },
    @{ Name = "Grafana";    Port = 3301; Url = "http://localhost:3301" },
    @{ Name = "Jaeger";     Port = 16686; Url = "http://localhost:16686" }
)

Write-Host ""
Write-Host "Task API - Secure Monitoring Access" -ForegroundColor Cyan
Write-Host "====================================" -ForegroundColor Cyan

# Resolve AWS CLI from PATH first, then check the standard AWS CLI v2 install path.
$awsCommand = Get-Command "aws" -ErrorAction SilentlyContinue
$AwsExe = $null
if ($awsCommand) {
    $AwsExe = $awsCommand.Source
}
if ([string]::IsNullOrWhiteSpace($AwsExe)) {
    $standardAwsPath = Join-Path $env:ProgramFiles "Amazon\AWSCLIV2\aws.exe"
    if (Test-Path $standardAwsPath) {
        $AwsExe = $standardAwsPath
    }
}
if ([string]::IsNullOrWhiteSpace($AwsExe) -or -not (Test-Path $AwsExe)) {
    throw "AWS CLI was not found. Install AWS CLI v2 or add its installation directory to PATH."
}

# Resolve the Session Manager plugin from PATH or its standard installation path.
$pluginCommand = Get-Command "session-manager-plugin" -ErrorAction SilentlyContinue
$PluginExe = $null
if ($pluginCommand) {
    $PluginExe = $pluginCommand.Source
}
if ([string]::IsNullOrWhiteSpace($PluginExe)) {
    $standardPluginPath = Join-Path $env:ProgramFiles "Amazon\SessionManagerPlugin\bin\session-manager-plugin.exe"
    if (Test-Path $standardPluginPath) {
        $PluginExe = $standardPluginPath
    }
}
if ([string]::IsNullOrWhiteSpace($PluginExe) -or -not (Test-Path $PluginExe)) {
    throw "Session Manager plugin was not found. Install it or add its installation directory to PATH."
}

if ([string]::IsNullOrWhiteSpace($env:AWS_ACCESS_KEY_ID) -or
    [string]::IsNullOrWhiteSpace($env:AWS_SECRET_ACCESS_KEY) -or
    [string]::IsNullOrWhiteSpace($env:AWS_SESSION_TOKEN)) {
    throw @"
AWS Academy temporary credentials are missing from this PowerShell window.
Set AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, and AWS_SESSION_TOKEN, then run this script again.
Do not put credentials in this script or commit them to Git.
"@
}

if ($env:AWS_SECRET_ACCESS_KEY -ne $env:AWS_SECRET_ACCESS_KEY.Trim()) {
    throw "AWS_SECRET_ACCESS_KEY contains leading or trailing whitespace. Correct it in this PowerShell window."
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

Write-Host "[2/3] Preparing SSM port-forwarding sessions..." -ForegroundColor Yellow
$started = @()
foreach ($tunnel in $Tunnels) {
    $parameterFile = Join-Path $env:TEMP ("task-api-ssm-{0}.json" -f $tunnel.Port)
    $parameters = @{
        portNumber = @([string]$tunnel.Port)
        localPortNumber = @([string]$tunnel.Port)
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
        Port = $tunnel.Port
        Url = $tunnel.Url
        Process = $process
    }

    Write-Host ("      Launched {0} tunnel (local port {1}), process ID {2}." -f $tunnel.Name, $tunnel.Port, $process.Id)
}

Start-Sleep -Seconds 4

$failed = @($started | Where-Object { $_.Process.HasExited })
if ($failed.Count -gt 0) {
    $names = ($failed | ForEach-Object { $_.Name }) -join ", "
    throw "One or more SSM processes exited immediately: $names. Check the AWS CLI session windows for the error."
}

Write-Host "[3/3] Tunnels launched." -ForegroundColor Green
Write-Host ""
Write-Host "Keep all three AWS CLI session windows open while using the dashboards." -ForegroundColor Yellow
foreach ($tunnel in $Tunnels) {
    Write-Host ("  {0,-11} {1}" -f ($tunnel.Name + ":"), $tunnel.Url) -ForegroundColor Cyan
    if (-not $NoBrowser) {
        Start-Process $tunnel.Url
    }
}
Write-Host ""
Write-Host "To stop access, close the three AWS CLI session windows (or press Ctrl+C in each)." -ForegroundColor Gray
