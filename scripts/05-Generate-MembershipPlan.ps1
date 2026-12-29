$ErrorActionPreference = "Stop"

# Define paths
$mappingFile = "./logs/employee-entra-mapping.json"
$policyFile = "./config/access-policy.json"
$outputFile = "./logs/membership-plan.json"

# Import existing data
$employees = Get-Content $mappingFile -Raw | ConvertFrom-Json
$policy = Get-Content $policyFile -Raw | ConvertFrom-Json

# Retrieve Entra groups using Azure CLI
$groupsJson = az rest `
    --method GET `
    --url 'https://graph.microsoft.com/v1.0/groups?$select=id,displayName&$top=100' `
    --output json

if ($LASTEXITCODE -ne 0) {
    throw "Failed to retrieve Entra groups."
}

$groups = ($groupsJson -join "`n") | ConvertFrom-Json

# Build membership plan
$membershipPlan = foreach ($employee in $employees) {

    if ($employee.MappingStatus -ne "Matched") {
        continue
    }

    $department = $employee.Department

    # Find department in access policy
    $policyEntry = $policy.PSObject.Properties |
        Where-Object { $_.Name -eq $department }

    if (-not $policyEntry) {
        Write-Warning "No policy found for $department"
        continue
    }

    foreach ($groupName in $policyEntry.Value) {

        $matchedGroups = @(
            $groups.value | Where-Object {
                $_.displayName -eq $groupName
            }
        )

        if ($matchedGroups.Count -eq 1) {
            [PSCustomObject]@{
                EmployeeId = $employee.EmployeeId
                DisplayName = $employee.DisplayName
                Department = $department
                EntraUserId = $employee.EntraObjectId
                GroupName = $groupName
                EntraGroupId = $matchedGroups[0].id
                PlanStatus = "Ready"
            }
        }
        else {
            [PSCustomObject]@{
                EmployeeId = $employee.EmployeeId
                DisplayName = $employee.DisplayName
                Department = $department
                EntraUserId = $employee.EntraObjectId
                GroupName = $groupName
                EntraGroupId = $null
                PlanStatus = "GroupMissingOrAmbiguous"
            }
        }
    }
}

# Export plan
$membershipPlan | ConvertTo-Json -Depth 5 |
    Set-Content -Path $outputFile

Write-Host "`nMembership plan generated: $outputFile"

$membershipPlan |
    Format-Table DisplayName, GroupName, PlanStatus
