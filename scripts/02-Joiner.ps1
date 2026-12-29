# ==========================================
# NexaTech - Joiner Automation
# Phase 1: Access Evaluation (Dry Run)
# ==========================================

$ErrorActionPreference = "Stop"

# File locations
$employeeFile = "./data/employees.example.csv"
$policyFile = "./config/access-policy.json"

# Validate files
if (-not (Test-Path $employeeFile)) {
    throw "Employee CSV file not found."
}

if (-not (Test-Path $policyFile)) {
    throw "Access policy JSON file not found."
}

# Import employee data
$employees = Import-Csv $employeeFile

# Import access policy
$policy = Get-Content $policyFile -Raw | ConvertFrom-Json -AsHashtable

Write-Host "`nNexaTech JML - Joiner Access Evaluation" -ForegroundColor Cyan

foreach ($employee in $employees) {

    Write-Host "`n-----------------------------------"
    Write-Host "Employee: $($employee.FirstName) $($employee.LastName)"
    Write-Host "Employee ID: $($employee.EmployeeId)"
    Write-Host "Department: $($employee.Department)"

    # Check employee status
    if ($employee.Status -ne "Active") {
        Write-Warning "Employee is not active. Skipping."
        continue
    }

    # Check department policy
    if (-not $policy.ContainsKey($employee.Department)) {
        Write-Warning "No access policy found for department: $($employee.Department)"
        continue
    }

    # Retrieve groups
    $groups = $policy[$employee.Department]

    Write-Host "`nGroups to assign:" -ForegroundColor Green

    foreach ($group in $groups) {
        Write-Host "  + $group"
    }
}

Write-Host "`nAccess evaluation completed." -ForegroundColor Cyan
