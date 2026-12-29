
$ErrorActionPreference = "Stop"

$mappingFile = "./logs/employee-entra-mapping.json"

# Load the latest employee-to-Entra mapping
$mapping = @(
    Get-Content $mappingFile -Raw | ConvertFrom-Json
)

# Only process matched users whose department differs
$moverCandidates = @(
    $mapping | Where-Object {
        $_.MappingStatus -eq "Matched" -and
        $_.DepartmentStatus -eq "DepartmentChange"
    }
)

if ($moverCandidates.Count -eq 0) {
    Write-Host "No employee attribute changes detected."
    return
}

# Validate candidates and display proposed changes
foreach ($employee in $moverCandidates) {

    if (-not $employee.EntraObjectId) {
        throw "Blocked: Missing Entra Object ID."
    }

    if (-not $employee.AccountEnabled) {
        throw "Blocked: Account is disabled."
    }

    [PSCustomObject]@{
        Employee       = $employee.DisplayName
        CurrentDept    = $employee.EntraDepartment
        NewDept        = $employee.Department
        CurrentJob     = $employee.EntraJobTitle
        NewJob         = $employee.JobTitle
    } | Format-List
}

Write-Host "Users to update: $($moverCandidates.Count)"

$confirmation = Read-Host "Type UPDATE ATTRIBUTES to continue"

if ($confirmation -ne "UPDATE ATTRIBUTES") {
    Write-Host "Update cancelled."
    return
}

foreach ($employee in $moverCandidates) {

    Write-Host "`nUpdating $($employee.DisplayName)..."

    # Retrieve the latest Entra ID attributes before making changes
    $getUri = "https://graph.microsoft.com/v1.0/users/$($employee.EntraObjectId)" +
              "?`$select=id,displayName,department,jobTitle,accountEnabled"

    $currentJson = az rest `
        --method GET `
        --url $getUri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Could not retrieve the latest Entra user attributes."
    }

    $current = ($currentJson -join "`n") | ConvertFrom-Json

    if ($current.displayName -ne $employee.DisplayName) {
        throw "Blocked: Entra display name does not match the mapping."
    }

    if (-not $current.accountEnabled) {
        throw "Blocked: Entra account is disabled."
    }

    # Build an update containing only attributes that differ
    $updates = @{}

    if ($current.department -ne $employee.Department) {
        $updates.department = $employee.Department
    }

    if ($current.jobTitle -ne $employee.JobTitle) {
        $updates.jobTitle = $employee.JobTitle
    }

    if ($updates.Count -eq 0) {
        Write-Host "No attribute changes needed."
        continue
    }

    $body = $updates | ConvertTo-Json -Compress

    $patchUri = "https://graph.microsoft.com/v1.0/users/$($employee.EntraObjectId)"

    az rest `
        --method PATCH `
        --url $patchUri `
        --body $body `
        --output none

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to update attributes for $($employee.DisplayName)."
    }

    # Verify the update by retrieving the attributes again
    $verifyJson = az rest `
        --method GET `
        --url $getUri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Update was submitted, but verification failed."
    }

    $verified = ($verifyJson -join "`n") | ConvertFrom-Json

    if (
        $verified.department -ne $employee.Department -or
        $verified.jobTitle -ne $employee.JobTitle
    ) {
        throw "Attribute verification failed for $($employee.DisplayName)."
    }

    Write-Host "Successfully updated and verified."
}

Write-Host "`nEmployee attribute update completed."
