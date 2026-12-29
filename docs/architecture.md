# JML Identity Lifecycle Automation – Architecture

## 1. Project Overview

This project demonstrates Joiner-Mover-Leaver (JML) identity lifecycle automation using PowerShell, Microsoft Graph API, and Microsoft Entra ID.

The objective is to reduce repetitive identity administration tasks, improve access consistency, and demonstrate how employee lifecycle events can be translated into controlled identity changes.

A CSV file acts as a simulated HR source of truth. PowerShell scripts process employee records, determine required access, compare desired access against existing Entra ID state, and perform approved changes through Microsoft Graph.

**Project scope:** This is a lab implementation using Microsoft Entra ID Free and test employee records.

## 2. Architecture

### High-Level Design

```mermaid
flowchart TD
    A["HR Source<br/>employees.example.csv"] --> B["PowerShell Automation"]
    C["Access Policy<br/>access-policy.json"] --> B
    B --> D["Microsoft Graph API"]
    D --> E["Microsoft Entra ID"]
    B --> F["Reconciliation Reports"]
    B --> G["Audit Logs"]
    H["Administrator"] --> B
```

### Component Responsibilities

| Component | Responsibility |
|---|---|
| Employee CSV | Simulates employee information and employment status |
| Access Policy JSON | Defines department-based group access |
| PowerShell | Processes lifecycle events and access policies |
| Microsoft Graph API | Provides identity and group management operations |
| Microsoft Entra ID | Stores user accounts, attributes, and group memberships |
| Logs | Stores plans, reconciliation results, and audit records |
| GitHub | Stores version-controlled automation scripts and documentation |

## 3. Identity Lifecycle Workflows

### 3.1 Joiner – Access Provisioning

The Joiner workflow identifies active employees and determines which Entra ID groups they should belong to.

Process:

1. Read employee records from the CSV.
2. Read department-based access requirements from the JSON policy.
3. Generate an access plan.
4. Map employees to existing Entra ID user accounts.
5. Generate a group membership plan.
6. Reconcile desired group memberships against current memberships.
7. Provision missing group memberships through Microsoft Graph.
8. Record the results in audit and reconciliation files.

**Important limitation:** The current implementation provisions access for existing Entra ID accounts. It does not yet create new Entra ID user accounts directly from the HR CSV.

### 3.2 Mover – Department and Access Changes

The Mover workflow simulates an employee transferring between departments.

Example: An employee moves from Finance to IT.

Process:

1. Update the employee's department and job title in the CSV.
2. Map the employee to their existing Entra ID account.
3. Identify differences between the desired employee attributes and current Entra ID attributes.
4. Generate the new department's access requirements.
5. Reconcile current group memberships against the desired access plan.
6. Provision the new required group membership.
7. Update the employee's Entra ID department and job title.
8. Verify that the new access is assigned.
9. Remove the previous department's group membership.
10. Record the changes in audit logs.

The lab currently demonstrates a Finance-to-IT department transfer.

### 3.3 Leaver – Account Deactivation and Access Removal

The Leaver workflow identifies inactive employees and performs controlled offboarding actions.

Process:

1. Identify employees marked as inactive in the CSV.
2. Map inactive employees to existing Entra ID accounts.
3. Identify matched accounts that are still enabled.
4. Display the accounts targeted for deactivation.
5. Require explicit administrator confirmation.
6. Disable the matched Entra ID account.
7. Verify that the account is disabled.
8. Retrieve the account's current group memberships.
9. Identify memberships belonging to the JML lab groups.
10. Remove those group memberships.
11. Verify the removals and record audit results.

The workflow includes safeguards to prevent group access removal while the account is still enabled.

## 4. PowerShell Script Inventory

| Script | Responsibility |
|---|---|
| 02-Joiner.ps1 | Evaluates employee records against access policy |
| 03-Generate-AccessPlan.ps1 | Generates the desired access plan |
| 04-Map-EmployeesToEntra.ps1 | Maps active employees to Entra ID accounts |
| 05-Generate-MembershipPlan.ps1 | Generates required group memberships |
| 06-Reconcile-Access.ps1 | Compares desired and existing access |
| 07-Provision-Access.ps1 | Adds missing group memberships |
| 08-Update-EmployeeAttributes.ps1 | Updates department and job title |
| 09-Remove-OldAccess.ps1 | Removes previous department access |
| 10-Disable-LeaverAccounts.ps1 | Disables matched inactive employee accounts |
| 11-Remove-LeaverGroupAccess.ps1 | Removes JML lab group memberships |

## 5. Security and Governance

The project incorporates several basic identity governance and security controls:

- **Scoped operations:** Scripts validate that group changes target the designated JML lab groups.
- **Explicit confirmation:** Destructive operations require administrator confirmation.
- **Pre-action validation:** Scripts recheck relevant account or membership state before making changes.
- **Verification:** Changes are checked against Entra ID after execution.
- **Audit logging:** Provisioning, account deactivation, and group removal activities are recorded.
- **Separation of policy and logic:** Department access requirements are maintained separately from PowerShell scripts.
- **Credential protection:** No passwords, client secrets, or access tokens are stored in the repository.
- **Git exclusions:** Generated logs and environment-specific files are excluded through `.gitignore`.

The current lab uses Azure CLI authentication and Microsoft Graph API requests. Production deployment would require a formal authentication design, documented least-privilege permissions, and appropriate approval controls.

## 6. Current Implementation and Limitations

The current project is a manually executed automation lab.

Implemented:

- Department-based access policy.
- Employee-to-Entra ID mapping.
- Group membership planning and reconciliation.
- Group membership provisioning.
- Department and job title updates.
- Old department access removal.
- Leaver account disabling.
- Leaver JML group access removal.
- Basic audit logging and execution safeguards.

Not yet implemented:

- Automated creation of new Entra ID accounts.
- A unified JML orchestration script.
- Automated execution through GitHub Actions.
- Automated test coverage.
- Formal approval integration.
- Automated session revocation.
- License, device, mailbox, and application-specific offboarding.

## 7. Future Architecture Improvements

The planned evolution of this project is:

1. **Reliability improvements:** Strengthen error handling, state validation, idempotency, and audit logging.
2. **Automated testing:** Introduce repeatable tests for Joiner, Mover, and Leaver scenarios.
3. **Unified orchestration:** Create a master workflow to coordinate lifecycle operations safely.
4. **GitHub Actions:** Introduce controlled workflow execution and CI/CD automation.
5. **Terraform:** Explore infrastructure-as-code for supported Entra ID resources.
6. **Production-grade authentication:** Evaluate managed identities or certificate-based application authentication where supported.

## 8. Technology Stack

- PowerShell 7
- Microsoft Entra ID
- Microsoft Graph API
- Azure CLI
- JSON
- CSV
- Git and GitHub
- GitHub Actions (planned)
- Terraform (planned)

---

**Project classification:** IAM / Identity Governance / Identity Lifecycle Automation

**Environment:** Microsoft Entra ID Free – Lab Tenant

**Implementation status:** Joiner access provisioning, Mover, and Leaver workflows implemented and manually validated. Full lifecycle orchestration remains in development.
