
$ErrorActionPreference = "Stop"

$reportFile = "./logs/access-reconciliation.json"
$auditFile = "./logs/access-removal-audit.json"

# Import reconciliation report
$report = @(
    Get-Content $reportFile -Raw | ConvertFrom-Json
)

# Select memberships requiring review
$removalCandidates = @(
    $report | Where-Object {
        $_.ReconciliationStatus -eq "Review"
    }
)

if ($removalCandidates.Count -eq 0) {
    Write-Host "No access removals require review."
    return
}

# Validate each proposed removal
foreach ($item in $removalCandidates) {

    if ($item.GroupName -notlike "JML-LAB-*") {
        throw "Blocked: Group is outside the JML lab scope."
    }

    if (-not $item.EntraUserId -or -not $item.EntraGroupId) {
        throw "Blocked: Missing user or group Object ID."
    }

    # Find the employee's required access plan
    $requiredAccess = @(
        $report | Where-Object {
            $_.EntraUserId -eq $item.EntraUserId -and
            $_.GroupName -eq "JML-LAB-IT" -and
            $_.ReconciliationStatus -eq "AlreadyAssigned"
        }
    )

    if ($requiredAccess.Count -eq 0) {
        throw "Blocked: Required IT access is not confirmed."
    }
}

# Display proposed removals
Write-Host "`nProposed access removals:"

$removalCandidates |
    Format-Table EmployeeId, DisplayName, GroupName

Write-Host "Total memberships to remove: $($removalCandidates.Count)"

# Require explicit approval
$confirmation = Read-Host "Type REMOVE ACCESS to continue"

if ($confirmation -ne "REMOVE ACCESS") {
    Write-Host "Access removal cancelled."
    return
}

# Prepare audit records
$audit = @()

foreach ($item in $removalCandidates) {

    Write-Host "`nProcessing $($item.DisplayName) -> $($item.GroupName)"

    # Verify the membership still exists
    $checkUri = "https://graph.microsoft.com/v1.0/users/$($item.EntraUserId)/memberOf/microsoft.graph.group" +
                "?`$select=id,displayName&`$top=100"

    $responseJson = az rest `
        --method GET `
        --url $checkUri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to verify current membership."
    }

    $response = ($responseJson -join "`n") | ConvertFrom-Json

    if ($response.'@odata.nextLink') {
        throw "Membership results require pagination."
    }

    $membershipExists = @(
        $response.value | Where-Object {
            $_.id -eq $item.EntraGroupId
        }
    ).Count -gt 0

    if (-not $membershipExists) {
        Write-Host "Skipped: Membership no longer exists."
        continue
    }

    # Remove the old group membership
    $removeUri = "https://graph.microsoft.com/v1.0/groups/$($item.EntraGroupId)/members/$($item.EntraUserId)/`$ref"

    az rest `
        --method DELETE `
        --url $removeUri `
        --output none

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to remove old group membership."
    }

    # Verify removal
    $verifyJson = az rest `
        --method GET `
        --url $checkUri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Removal submitted, but verification failed."
    }

    $verified = ($verifyJson -join "`n") | ConvertFrom-Json

    if ($verified.'@odata.nextLink') {
        throw "Verification requires pagination."
    }

    $stillAssigned = @(
        $verified.value | Where-Object {
            $_.id -eq $item.EntraGroupId
        }
    ).Count -gt 0

    if ($stillAssigned) {
        throw "Removal verification failed."
    }

    Write-Host "Successfully removed and verified."

    $audit += [PSCustomObject]@{
        EmployeeId = $item.EmployeeId
        DisplayName = $item.DisplayName
        GroupName = $item.GroupName
        EntraUserId = $item.EntraUserId
        EntraGroupId = $item.EntraGroupId
        Action = "MembershipRemoved"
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
    Set-Content -Path $auditFile

Write-Host "`nAccess removal process completed."
Write-Host "Audit report: $auditFile"
