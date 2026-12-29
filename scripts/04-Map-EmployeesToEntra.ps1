$ErrorActionPreference = "Stop"

# Define project paths
$employeeFile = "./data/employees.example.csv"
$outputFile = "./logs/employee-entra-mapping.json"

# Confirm Azure CLI is authenticated
$meJson = az rest `
    --method GET `
    --url 'https://graph.microsoft.com/v1.0/me?$select=userPrincipalName' `
    --output json

if ($LASTEXITCODE -ne 0) {
    throw "Azure CLI authentication or Microsoft Graph lookup failed."
}

$me = $meJson | ConvertFrom-Json
$tenantDomain = ($me.userPrincipalName -split "@")[1]

# Import employee records
$employees = Import-Csv $employeeFile

# Map employees to Entra accounts
$mapping = foreach ($employee in $employees) {

    if ($employee.Status -ne "Active") {
        continue
    }

    $localPart = "$($employee.FirstName.ToLower()).$($employee.LastName.ToLower()).jml"
    $upn = "$localPart@$tenantDomain"

    $uri = "https://graph.microsoft.com/v1.0/users/$upn" +
           "?`$select=id,displayName,userPrincipalName,department,jobTitle,accountEnabled"

    $userJson = az rest `
        --method GET `
        --url $uri `
        --output json `
        2>$null

    if ($LASTEXITCODE -ne 0) {
        [PSCustomObject]@{
            EmployeeId = $employee.EmployeeId
            DisplayName = "$($employee.FirstName) $($employee.LastName)"
            UserPrincipalName = $upn
            EntraObjectId = $null
            MappingStatus = "LookupFailed"
        }

        continue
    }

    $user = ($userJson -join "`n") | ConvertFrom-Json

    # Verify identity independently of department
    if ($user.displayName -eq "$($employee.FirstName) $($employee.LastName)") {

        $departmentStatus = if ($user.department -eq $employee.Department) {
            "InSync"
        }
        else {
            "DepartmentChange"
        }

        [PSCustomObject]@{
            EmployeeId = $employee.EmployeeId
            DisplayName = $user.displayName
            Department = $employee.Department
            EntraDepartment = $user.department
            DepartmentStatus = $departmentStatus
            JobTitle = $employee.JobTitle
            EntraJobTitle = $user.jobTitle
            UserPrincipalName = $user.userPrincipalName
            EntraObjectId = $user.id
            AccountEnabled = $user.accountEnabled
            MappingStatus = "Matched"
        }
    }
    else {
        [PSCustomObject]@{
            EmployeeId = $employee.EmployeeId
            DisplayName = "$($employee.FirstName) $($employee.LastName)"
            UserPrincipalName = $upn
            EntraObjectId = $null
            MappingStatus = "AttributeMismatch"
        }
    }
}

# Export mapping
$mapping | ConvertTo-Json -Depth 5 |
    Set-Content -Path $outputFile

Write-Host "`nEmployee-to-Entra mapping generated: $outputFile"

$mapping |
    Format-Table EmployeeId, DisplayName, Department, EntraDepartment, DepartmentStatus, MappingStatus
