$ErrorActionPreference = "Stop"

$employeeFile = "./data/employees.example.csv"
$policyFile = "./config/access-policy.json"

$employees = Import-Csv $employeeFile
$policy = Get-Content $policyFile -Raw | ConvertFrom-Json -AsHashtable

$accessPlan = foreach ($employee in $employees) {

    if ($employee.Status -ne "Active") {
        continue
    }

    if (-not $policy.ContainsKey($employee.Department)) {
        Write-Warning "No policy found for $($employee.Department)"
        continue
    }

    [PSCustomObject]@{
        EmployeeId = $employee.EmployeeId
        Name       = "$($employee.FirstName) $($employee.LastName)"
        Department = $employee.Department
        Groups     = $policy[$employee.Department]
    }
}

$accessPlan | ConvertTo-Json -Depth 5 |
    Set-Content "./logs/access-plan.json"

Write-Host "Access plan generated successfully." -ForegroundColor Green
