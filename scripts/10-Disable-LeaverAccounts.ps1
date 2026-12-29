
$ErrorActionPreference = "Stop"

$mappingFile = "./logs/leaver-entra-mapping.json"
$auditFile = "./logs/leaver-audit.json"

# Import leaver mapping
$leavers = @(
    Get-Content $mappingFile -Raw | ConvertFrom-Json
)

# Select only matched, currently enabled accounts
$disableCandidates = @(
    $leavers | Where-Object {
        $_.MappingStatus -eq "Matched" -and
        $_.AccountEnabled -eq $true
    }
)

if ($disableCandidates.Count -eq 0) {
    Write-Host "No enabled leaver accounts require disabling."
    return
}

# Validate candidates
foreach ($employee in $disableCandidates) {

    if (-not $employee.EntraObjectId) {
        throw "Blocked: Missing Entra Object ID."
    }
}

# Display proposed changes
Write-Host "`nAccounts proposed for disabling:"

$disableCandidates |
    Format-Table EmployeeId, DisplayName, AccountEnabled

Write-Host "Total accounts: $($disableCandidates.Count)"

# Require explicit approval
$confirmation = Read-Host "Type DISABLE ACCOUNTS to continue"

if ($confirmation -ne "DISABLE ACCOUNTS") {
    Write-Host "Account disabling cancelled."
    return
}

$audit = @()

foreach ($employee in $disableCandidates) {

    Write-Host "`nProcessing $($employee.DisplayName)..."

    $uri = "https://graph.microsoft.com/v1.0/users/$($employee.EntraObjectId)" +
           "?`$select=id,displayName,accountEnabled"

    # Retrieve latest account status
    $currentJson = az rest `
        --method GET `
        --url $uri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Could not retrieve current account status."
    }

    $current = ($currentJson -join "`n") | ConvertFrom-Json

    if ($current.displayName -ne $employee.DisplayName) {
        throw "Blocked: Display name mismatch."
    }

    if (-not $current.accountEnabled) {
        Write-Host "Skipped: Account is already disabled."
        continue
    }

    # Disable account
    $body = @{
        accountEnabled = $false
    } | ConvertTo-Json -Compress

    az rest `
        --method PATCH `
        --url "https://graph.microsoft.com/v1.0/users/$($employee.EntraObjectId)" `
        --body $body `
        --output none

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to disable account."
    }

    # Verify account status
    $verifyJson = az rest `
        --method GET `
        --url $uri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Account update submitted, but verification failed."
    }

    $verified = ($verifyJson -join "`n") | ConvertFrom-Json

    if ($verified.accountEnabled -ne $false) {
        throw "Account disable verification failed."
    }

    Write-Host "Successfully disabled and verified."

    $audit += [PSCustomObject]@{
        EmployeeId = $employee.EmployeeId
        DisplayName = $employee.DisplayName
        EntraUserId = $employee.EntraObjectId
        Action = "AccountDisabled"
        Timestamp = (Get-Date).ToUniversalTime().ToString("o")
        Status = "Success"
    }
}

# Append audit records
$existingAudit = @()

if (Test-Path $auditFile) {
    $existingAudit = @(
        Get-Content $auditFile -Raw | ConvertFrom-Json
    )
}

$combinedAudit = @($existingAudit) + @($audit)

$combinedAudit | ConvertTo-Json -Depth 5 |
    Set-Content $auditFile

Write-Host "`nLeaver account disabling completed."
Write-Host "Audit report: $auditFile"
