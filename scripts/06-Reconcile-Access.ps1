$ErrorActionPreference = "Stop"

# Define file paths
$planFile = "./logs/membership-plan.json"
$outputFile = "./logs/access-reconciliation.json"

# Import membership plan
$membershipPlan = @(
    Get-Content $planFile -Raw | ConvertFrom-Json
)

# Create a unique list of employees while preserving their details
$uniqueEmployees = @(
    $membershipPlan |
        Group-Object EntraUserId |
        ForEach-Object {
            $_.Group[0]
        }
)

# Store existing memberships for each employee
$existingMemberships = @{}

# Retrieve existing group memberships
foreach ($employee in $uniqueEmployees) {

    $userId = $employee.EntraUserId

    $uri = "https://graph.microsoft.com/v1.0/users/$userId/memberOf/microsoft.graph.group" +
           "?`$select=id,displayName&`$top=100"

    $responseJson = az rest `
        --method GET `
        --url $uri `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Failed to retrieve memberships for an employee."
    }

    $response = ($responseJson -join "`n") | ConvertFrom-Json

    # Prevent incomplete reconciliation if results are paginated
    if ($response.'@odata.nextLink') {
        throw "Membership results exceed the first page. Pagination must be handled."
    }

    # Keep only our lab groups
    $existingMemberships[$userId] = @(
        $response.value | Where-Object {
            $_.displayName -like "JML-LAB-*"
        }
    )
}

# Compare desired access against existing access
$reconciliation = @(
    foreach ($plannedAccess in $membershipPlan) {

        $actualGroups = $existingMemberships[$plannedAccess.EntraUserId]

        $alreadyAssigned = @(
            $actualGroups | Where-Object {
                $_.id -eq $plannedAccess.EntraGroupId
            }
        ).Count -gt 0

        [PSCustomObject]@{
            EmployeeId = $plannedAccess.EmployeeId
            DisplayName = $plannedAccess.DisplayName
            GroupName = $plannedAccess.GroupName
            EntraUserId = $plannedAccess.EntraUserId
            EntraGroupId = $plannedAccess.EntraGroupId
            ReconciliationStatus = if ($alreadyAssigned) {
                "AlreadyAssigned"
            }
            else {
                "Missing"
            }
        }
    }

    # Identify existing lab memberships not required by the policy
    foreach ($employee in $uniqueEmployees) {

        $userId = $employee.EntraUserId

        $employeePlan = @(
            $membershipPlan | Where-Object {
                $_.EntraUserId -eq $userId
            }
        )

        foreach ($actualGroup in $existingMemberships[$userId]) {

            $requiredGroup = @(
                $employeePlan | Where-Object {
                    $_.EntraGroupId -eq $actualGroup.id
                }
            )

            if ($requiredGroup.Count -eq 0) {
                [PSCustomObject]@{
                    EmployeeId = $employee.EmployeeId
                    DisplayName = $employee.DisplayName
                    GroupName = $actualGroup.displayName
                    EntraUserId = $userId
                    EntraGroupId = $actualGroup.id
                    ReconciliationStatus = "Review"
                }
            }
        }
    }
)

# Export reconciliation report
$reconciliation | ConvertTo-Json -Depth 5 |
    Set-Content -Path $outputFile

Write-Host "`nAccess reconciliation generated: $outputFile"

$reconciliation |
    Format-Table DisplayName, GroupName, ReconciliationStatus
