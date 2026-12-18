# Load fresh AWS Academy temporary credentials into the CURRENT PowerShell process.
# Dot-source this file so the environment variables remain available to the caller:
#   . .\scripts\set-aws-credentials.ps1
# Credentials are never written to disk or printed by this script.

$ErrorActionPreference = "Stop"
$expectedAccount = "765037422016"
$region = "us-east-1"

$awsCommand = Get-Command "aws" -ErrorAction SilentlyContinue
$awsExe = $null
if ($awsCommand) { $awsExe = $awsCommand.Source }
if ([string]::IsNullOrWhiteSpace($awsExe)) {
    $candidate = Join-Path $env:ProgramFiles "Amazon\AWSCLIV2\aws.exe"
    if (Test-Path $candidate) { $awsExe = $candidate }
}
if ([string]::IsNullOrWhiteSpace($awsExe) -or -not (Test-Path $awsExe)) {
    throw "AWS CLI v2 was not found. Install it or add it to PATH."
}

Write-Host ""
Write-Host "AWS Academy temporary credential setup" -ForegroundColor Cyan
Write-Host "Retrieve fresh values from AWS Academy > AWS Details > AWS CLI." -ForegroundColor Yellow
Write-Host "Credentials will be held only in this PowerShell process; they will not be saved." -ForegroundColor Yellow
Write-Host ""

$accessKey = Read-Host "AWS Access Key ID"
$secretSecure = Read-Host "AWS Secret Access Key" -AsSecureString
$tokenSecure = Read-Host "AWS Session Token" -AsSecureString

function ConvertFrom-SecureInput {
    param([System.Security.SecureString]$Value)
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
}

$secret = ConvertFrom-SecureInput $secretSecure
$token = ConvertFrom-SecureInput $tokenSecure

if ([string]::IsNullOrWhiteSpace($accessKey) -or
    [string]::IsNullOrWhiteSpace($secret) -or
    [string]::IsNullOrWhiteSpace($token)) {
    Remove-Item Env:\AWS_ACCESS_KEY_ID, Env:\AWS_SECRET_ACCESS_KEY, Env:\AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
    throw "One or more credential fields were empty. Run the script again."
}
if ($secret -ne $secret.Trim() -or $token -ne $token.Trim()) {
    Remove-Item Env:\AWS_ACCESS_KEY_ID, Env:\AWS_SECRET_ACCESS_KEY, Env:\AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
    throw "Secret key or session token contains leading/trailing whitespace. Run the script again carefully."
}

$env:AWS_ACCESS_KEY_ID = $accessKey
$env:AWS_SECRET_ACCESS_KEY = $secret
$env:AWS_SESSION_TOKEN = $token
$env:AWS_DEFAULT_REGION = $region

# Drop local references as soon as the process environment has been populated.
$secret = $null
$token = $null
$secretSecure.Dispose()
$tokenSecure.Dispose()

Write-Host "[1/2] Verifying AWS identity..." -ForegroundColor Yellow
$identityJson = & $awsExe sts get-caller-identity --output json --region $region
if ($LASTEXITCODE -ne 0) {
    Remove-Item Env:\AWS_ACCESS_KEY_ID, Env:\AWS_SECRET_ACCESS_KEY, Env:\AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
    throw "AWS authentication failed. Refresh your AWS Academy credentials and run this script again."
}
$identity = $identityJson | ConvertFrom-Json
if ($identity.Account -ne $expectedAccount) {
    Remove-Item Env:\AWS_ACCESS_KEY_ID, Env:\AWS_SECRET_ACCESS_KEY, Env:\AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
    throw "Authenticated account '$($identity.Account)' does not match the expected Learner Lab account."
}

Write-Host "[2/2] Credentials loaded and identity verified for account $expectedAccount." -ForegroundColor Green
Write-Host "You can now run .\scripts\start-monitoring.ps1 in this PowerShell window." -ForegroundColor Cyan
