
$ErrorActionPreference = "Stop"

$mappingFile = "./logs/leaver-entra-mapping.json"
$auditFile = "./logs/leaver-audit.json"

# Import leaver mapping
$leavers = @(
    Get-Content $mappingFile -Raw | ConvertFrom-Json
)

# Select matched leaver accounts
$leaverCandidates = @(
    $leavers | Where-Object {
        $_.MappingStatus -eq "Matched"
    }
)

if ($leaverCandidates.Count -eq 0) {
    Write-Host "No matched leaver accounts found."
    return
}

# Collect JML lab group memberships
$removalPlan = @()

foreach ($employee in $leaverCandidates) {

    if (-not $employee.EntraObjectId) {
        throw "Blocked: Missing Entra Object ID."
    }

    # Verify the account is currently disabled
    $accountUri = "https://graph.microsoft.com/v1.0/users/$($employee.EntraObjectId)?`$select=id,accountEnabled"

    $accountJson = az rest `
        --method GET `
        --url $accountUri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Could not verify account state."
    }

    $account = ($accountJson -join "`n") | ConvertFrom-Json

    if ($account.accountEnabled -ne $false) {
        throw "Blocked: Account must be disabled before group removal."
    }

    $uri = "https://graph.microsoft.com/v1.0/users/$($employee.EntraObjectId)/memberOf/microsoft.graph.group" +
           "?`$select=id,displayName&`$top=100"

    $responseJson = az rest `
        --method GET `
        --url $uri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to retrieve group memberships."
    }

    $response = ($responseJson -join "`n") | ConvertFrom-Json

    if ($response.'@odata.nextLink') {
        throw "Membership results require pagination."
    }

    foreach ($group in $response.value) {

        if ($group.displayName -like "JML-LAB-*") {

            $removalPlan += [PSCustomObject]@{
                EmployeeId = $employee.EmployeeId
                DisplayName = $employee.DisplayName
                EntraUserId = $employee.EntraObjectId
                GroupName = $group.displayName
                EntraGroupId = $group.id
            }
        }
    }
}

if ($removalPlan.Count -eq 0) {
    Write-Host "No JML lab memberships found."
    return
}

# Display proposed removals
Write-Host "`nProposed group membership removals:"

$removalPlan |
    Format-Table EmployeeId, DisplayName, GroupName

Write-Host "Total memberships: $($removalPlan.Count)"

# Require explicit approval
$confirmation = Read-Host "Type REMOVE LEAVER ACCESS to continue"

if ($confirmation -ne "REMOVE LEAVER ACCESS") {
    Write-Host "Group removal cancelled."
    return
}

$audit = @()

foreach ($item in $removalPlan) {

    Write-Host "`nRemoving $($item.GroupName) from $($item.DisplayName)..."

    $removeUri = "https://graph.microsoft.com/v1.0/groups/$($item.EntraGroupId)/members/$($item.EntraUserId)/`$ref"

    az rest `
        --method DELETE `
        --url $removeUri `
        --output none

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to remove group membership."
    }

    # Verify removal
    $checkUri = "https://graph.microsoft.com/v1.0/users/$($item.EntraUserId)/memberOf/microsoft.graph.group" +
                "?`$select=id,displayName&`$top=100"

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
        throw "Group removal verification failed."
    }

    Write-Host "Successfully removed and verified."

    $audit += [PSCustomObject]@{
        EmployeeId = $item.EmployeeId
        DisplayName = $item.DisplayName
        EntraUserId = $item.EntraUserId
        GroupName = $item.GroupName
        EntraGroupId = $item.EntraGroupId
        Action = "GroupMembershipRemoved"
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

Write-Host "`nLeaver group removal completed."
Write-Host "Audit report: $auditFile"
