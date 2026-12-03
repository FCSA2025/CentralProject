# Resume the ReMics production-domain move here

Updated: 2026-12-03 18:45 EST

This file is the cross-profile starting point. It is safe to use when logged
in as either the current domain account or
`IIS-REMICS-PROD\Administrator`. Cursor chat history is not required.

## Current state

- Repository: `E:\AIProjects\CentralProject`
- Branch: `cursor/fcsa-static-site`
- A1–A11: complete; do not repeat them.
- A12: in progress.
- Cutover: **NO-GO**.
- The server has not joined `cloudmicsprod.ca`.
- No live DSN, `web.config`, IIS identity, scheduled-task, SQL-job, ACL, NIC
  DNS, or domain-membership change is authorized yet.

## Open these records

1. Authoritative handoff:
   [docs/remicsdev/prod-domain-move-next-session-2026-12-02.md](docs/remicsdev/prod-domain-move-next-session-2026-12-02.md)
2. A12 decisions:
   [docs/remicsdev/prod-domain-move-a12-configuration-sheet.md](docs/remicsdev/prod-domain-move-a12-configuration-sheet.md)
3. Checklist:
   [docs/remicsdev/prod-domain-move-cutover-sheet.md](docs/remicsdev/prod-domain-move-cutover-sheet.md)
4. Runbook:
   [docs/remicsdev/prod-domain-move-cutover-runbook.md](docs/remicsdev/prod-domain-move-cutover-runbook.md)
5. Evidence pointer: `E:\DomainMoveEvidence\CURRENT.txt`

## Next action

Open elevated Windows PowerShell and run:

```powershell
Set-Location 'E:\AIProjects\CentralProject'
Set-ExecutionPolicy Bypass -Scope Process -Force
& '.\scripts\Test-ProdDomainMoveA12Ldap.ps1'
```

Enter the current `CLOUDMICSPROD\IISReMicsSer` credential only in the secure
`Get-Credential` dialog. The test performs an authenticated LDAP bind/search,
changes nothing in Active Directory, and writes sanitized evidence under
`E:\DomainMoveEvidence\20261202-1211`.

The password is intentionally not present in the repository, scripts,
evidence, Git history, or this file. Retrieve it from the approved secure
store or enter it from operator knowledge. Suggested secure-store label:
`ReMics / cloudmicsprod / IISReMicsSer / temporary cutover`.

After the test, copy only the `A12_LDAP_COPY` output into the working chat.
A12 still requires:

- LDAP bind/search `PASS`.
- Secure-store retrieval confirmation outside the old profile.
- Approval of the sanitized A12 decision sheet.

Do not proceed to A13 or begin the domain join until A12 is explicitly closed.
