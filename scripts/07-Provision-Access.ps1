$ErrorActionPreference = "Stop"

$reportFile = "./logs/access-reconciliation.json"

# Import the latest reconciliation report
$reconciliation = @(
    Get-Content $reportFile -Raw | ConvertFrom-Json
)

# Select only missing memberships
$missingAccess = @(
    $reconciliation | Where-Object {
        $_.ReconciliationStatus -eq "Missing"
    }
)

# Stop if there is nothing to provision
if ($missingAccess.Count -eq 0) {
    Write-Host "No missing access to provision."
    return
}

# Validate all proposed changes before making any writes
foreach ($item in $missingAccess) {

    if ($item.GroupName -notlike "JML-LAB-*") {
        throw "Blocked: Group is outside the JML lab scope."
    }

    if (-not $item.EntraUserId -or -not $item.EntraGroupId) {
        throw "Blocked: Missing user or group Object ID."
    }
}

# Display the proposed changes
Write-Host "`nProposed access changes:"
$missingAccess |
    Format-Table DisplayName, GroupName, ReconciliationStatus

Write-Host "Total memberships to add: $($missingAccess.Count)"

# Require explicit approval
$confirmation = Read-Host "Type PROVISION to continue"

if ($confirmation -ne "PROVISION") {
    Write-Host "Provisioning cancelled."
    return
}

# Provision each missing membership
foreach ($item in $missingAccess) {

    Write-Host "`nProcessing $($item.DisplayName) -> $($item.GroupName)"

    # Check current direct memberships again
    $checkUri = "https://graph.microsoft.com/v1.0/users/$($item.EntraUserId)/memberOf/microsoft.graph.group" +
                "?`$select=id&`$top=100"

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

    $alreadyAssigned = @(
        $response.value | Where-Object {
            $_.id -eq $item.EntraGroupId
        }
    ).Count -gt 0

    if ($alreadyAssigned) {
        Write-Host "Skipped: Membership already exists."
        continue
    }

    # Add the user to the group
    $uri = "https://graph.microsoft.com/v1.0/groups/$($item.EntraGroupId)/members/`$ref"

    $body = @{
        "@odata.id" = "https://graph.microsoft.com/v1.0/directoryObjects/$($item.EntraUserId)"
    } | ConvertTo-Json -Compress

    az rest --method POST --url $uri --body $body

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to provision $($item.DisplayName)."
    }

    Write-Host "Successfully provisioned."
}

Write-Host "`nProvisioning completed."
