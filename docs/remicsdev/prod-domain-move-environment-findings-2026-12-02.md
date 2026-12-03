# Production-domain move — verified environment findings

Captured through 2026-12-02 17:30 EST.

This is the sanitized, durable inventory of what was learned about the
production domain controller and server 39 during A1–A3. Detailed security
exports and GPO backups remain in the restricted evidence root:

`E:\DomainMoveEvidence\20261202-1211`

Exact resume point:
[prod-domain-move-next-session-2026-12-02.md](prod-domain-move-next-session-2026-12-02.md).

## Production domain and domain controller

Directly verified by the A2 script on 2026-12-02:

- DNS domain: `cloudmicsprod.ca`
- NetBIOS domain: `CLOUDMICSPROD`
- Domain DN: `DC=cloudmicsprod,DC=ca`
- Domain controller: `WIN-BICBDCV88UR.cloudmicsprod.ca`
- DC IPv4: `10.0.0.85`
- OS: Microsoft Windows Server 2012 R2 Standard, version `6.3.9600`
- AD site: `Default-First-Site-Name`
- Global Catalog: yes
- Domain-controller count: exactly one
- DSA object GUID: `bb6bffcc-1a1f-4641-842e-fb5af1db6ea9`
- DSA invocation ID: `bb6bffcc-1a1f-4641-842e-fb5af1db6ea9`
- `SYSVOL` and `NETLOGON` shares are published.
- DCDIAG Advertising, SysVolCheck, and NetLogons passed.
- Partner replication is not applicable because this is a single-DC domain.
  The original `repadmin` exit 234 was a script false failure, not evidence of
  failed AD replication.

Operational consequence:

- This production domain has no second DC for AD/DNS redundancy or replication
  cross-checks. The GPO backups and recovery ownership are therefore important.

## Production operator and service identities

Directly verified:

- Operator: `CLOUDMICSPROD\jscott`
- Operator SID: `S-1-5-21-222493761-4099781843-3581977685-1185`
- Operator account enabled: yes
- Effective Domain Admin membership: yes
- IIS service account: `CLOUDMICSPROD\IISReMicsSer`
- IIS service SID: `S-1-5-21-222493761-4099781843-3581977685-1321`
- IIS service account enabled: yes
- Password never expires: yes
- Password expired: no
- Locked out: no
- Account expiration: none
- Primary group: Domain Users, RID 513
- Additional direct groups: none
- Effective groups: Domain Users only
- Privileged group memberships: none detected

Passwords and keys were not recorded.

## Production computer object and OU

Directly verified:

- OU: `OU=MICS IIS,DC=cloudmicsprod,DC=ca`
- Exactly one domain-wide computer object has sAMAccountName
  `IIS-REMICS-PROD$`.
- Computer DN:
  `CN=IIS-REMICS-PROD,OU=MICS IIS,DC=cloudmicsprod,DC=ca`
- Computer SID: `S-1-5-21-222493761-4099781843-3581977685-1322`
- Computer object enabled: yes
- `DNSHostName`: blank, which is expected for the pre-created object before
  the join
- No object currently uses
  `IIS-REMICS-PROD.cloudmicsprod.ca` as its `DNSHostName`.

## Production DNS

Directly verified on the production DC:

- `remicsdev.cloudmicsprod.ca` resolves only to `10.0.0.39`.
- The record existed before the server joined the production domain.

A4 still must verify production DNS/SRV resolution and required AD ports from
server 39 without changing its current NIC configuration.

## MICS IIS Server Rights GPO

Identity and targeting:

- Name: `MICS IIS Server Rights`
- GUID: `{4AB59DD9-EF2A-4976-9452-92D831913CF8}`
- Status: all settings enabled
- WMI filter: none
- Sole link: `cloudmicsprod.ca/MICS IIS`
- Link enabled: yes
- Link enforced: no
- Link order: 1
- Apply permission: Authenticated Users
- Edit/security owners include Domain Admins, Enterprise Admins, and SYSTEM.
- Enterprise Domain Controllers has read permission.

Original state before correction:

- Computer AD version: 3
- Computer SYSVOL version: 3
- Original GPO backup ID:
  `19408a66-cb27-48c6-ad1e-f6587f188d7f`
- Original live `GptTmpl.inf` SHA-256:
  `8175BF45F0461D2E79409A95B4A64ADB32A789D371ADFE1F6CF68EA338A84A81`
- Original live `GPT.ini` SHA-256:
  `A97D6B04C2ABEB02C6F1456B8602C521C5684875731FF7ABAC94F5C6C1C662B9`
- The original template had been written directly into SYSVOL.
- It contained all five intended rights and the production service SID, but
  omitted one or more standard Windows/IIS principals from every list.
- User Rights Assignment replaces configured lists rather than merging with
  local effective lists, so the original template was not accepted.

Original backup evidence:

- ZIP:
  `E:\DomainMoveEvidence\20261202-1211\ReMics-A3-20261202-132108.zip`
- ZIP size: 23,524 bytes
- ZIP entries: 13, all readable
- ZIP SHA-256:
  `04FB8384A8C47589DFA4DDAD6CDCEB2E2CECC7532E26A27A2503F7C32BCD8854`
- Standalone and backup `GptTmpl.inf` copies matched.

Corrected template:

- Generated on the DC without changing the GPO.
- Generated INF:
  `C:\Temp\ReMics-A3-Correction\20261202-143913\Mics-IIS-Server-Rights-corrected.inf`
- Generated INF SHA-256:
  `DE7E39301E403A7F044D3FFD30D48942E429DCF6664EEFD3A431D46FDDD07D87`
- Imported at approximately 16:53 EST using supported Windows Server 2012
  Group Policy Management Editor:
  **Computer Configuration → Policies → Windows Settings → Security Settings
  → Import Policy**.
- The whole-GPO Import Settings wizard was not used.
- No direct SYSVOL edit was used for the correction.

Corrected assignments:

- `SeImpersonatePrivilege`: LOCAL SERVICE, NETWORK SERVICE, SERVICE,
  Administrators, IIS_IUSRS, `CLOUDMICSPROD\IISReMicsSer`
- `SeAssignPrimaryTokenPrivilege`: LOCAL SERVICE, NETWORK SERVICE, SERVICE,
  Administrators, IIS_IUSRS, `CLOUDMICSPROD\IISReMicsSer`
- `SeIncreaseQuotaPrivilege`: LOCAL SERVICE, NETWORK SERVICE, Administrators,
  IIS_IUSRS, `CLOUDMICSPROD\IISReMicsSer`
- `SeBatchLogonRight`: SERVICE, Administrators, IIS_IUSRS,
  `CLOUDMICSPROD\IISReMicsSer`
- `SeServiceLogonRight`: Administrators, IIS_IUSRS,
  `CLOUDMICSPROD\IISReMicsSer`

Post-import verification:

- A3 inspection: `PASS=20 REVIEW=0 FAIL=0`
- Computer AD version: 4
- Computer SYSVOL version: 4
- Corrected GPO backup ID:
  `04e0190f-306b-4173-b4a7-872b9a2b0c82`
- Corrected live `GptTmpl.inf` SHA-256:
  `3E15B88A6D12199848C6F607C5543E3F8DEA43F3F85C18C1BE04D551D774F07D`
- Corrected live `GPT.ini` SHA-256:
  `24AA6E8D61C1E0CEBF8A21AE277F5E3C31658788ED2807C9CA6BDB7D9BB7842E`
- All five service SID tests passed.
- All five Windows/IIS preservation comparisons passed.

Still pending:

- Zip and copy corrected artifact folder
  `C:\Temp\ReMics-A3\20261202-171808` from the DC to restricted evidence.
- Copy the actual corrected INF from the DC to restricted evidence.
- Verify both copied files on server 39.
- Rerun A2 once against corrected GPO version 4.

## Server 39 — directly verified current system state

Directly captured on 2026-12-02 at approximately 17:25 EST:

- Hostname: `IIS-REMICS-PROD`
- OS: Microsoft Windows Server 2022 Datacenter
- OS version: `10.0.20348`
- Current domain: `cloudmicsdev.ca`
- Domain joined: yes
- Manufacturer: Amazon EC2
- EC2 instance type/model reported by Windows: `t3a.large`
- Active interface: `Ethernet 3`
- IPv4: `10.0.0.39`
- Default gateway: `10.0.0.1`
- Current DNS server: `10.0.0.131` only
- Current time source: `time.windows.com,0x8`
- Time stratum: 5
- Last successful sync observed:
  `2026-12-02 17:24:54 EST`

Consequences:

- Server 39 is confirmed to be EC2; snapshot/restore ownership is still not
  assigned.
- The NIC still uses development DNS. This is correct before cutover.
- Do not add production DNS as a secondary while still joined to the
  development domain.
- During cutover the NIC must change to approved production AD DNS only.
- Domain time should take over after the production join; verify it explicitly.

Sanitized direct capture:

`E:\DomainMoveEvidence\20261202-1211\server39-system-facts-20261202-1725.txt`

## Server 39 — evidence storage

Directly verified:

- Evidence base: `E:\DomainMoveEvidence`
- Current evidence root: `E:\DomainMoveEvidence\20261202-1211`
- Stable pointer: `E:\DomainMoveEvidence\CURRENT.txt`
- Created by `CLOUDMICSDEV\jscott` on `IIS-ReMics-Prod`.
- Base ACL inheritance disabled.
- Full control granted only to SYSTEM, local Administrators, and
  `CLOUDMICSDEV\jscott`.
- Timestamped root inherits those restricted permissions.
- After the join, `CLOUDMICSPROD\jscott` must be granted access before the
  old-domain ACE is removed.

## Server 39 — current effective user-right baseline

The complete pre-join export is restricted evidence:

`E:\DomainMoveEvidence\20261202-1211\server39-before-secpol.inf`

Relevant findings:

- The current effective lists are much broader than the first production GPO
  template.
- They contain old-development-domain SIDs that must not be blindly copied into
  the production GPO.
- They also contain standard principals needed for Windows/IIS compatibility:
  LOCAL SERVICE (`S-1-5-19`), NETWORK SERVICE (`S-1-5-20`), SERVICE
  (`S-1-5-6`), Administrators (`S-1-5-32-544`), and IIS_IUSRS
  (`S-1-5-32-568`).
- The corrected production GPO deliberately preserves the relevant standard
  principals and adds the dedicated production IIS service SID.
- The GPO has not applied to server 39 because the server has not joined
  `cloudmicsprod.ca`.

## Server 39 — recorded configuration not reverified during A1–A3

These are established in the runbook/plans but still require their designated
Phase A verification:

- Current remicsdev app-pool identity is recorded as
  `CLOUDMICSDEV\IISReMicsSer`.
- Live website and DSN are still recorded as pointing to development
  `remicsdev`.
- `\Remicsdev\Remicsdev Update Queue Local` is recorded disabled.
- New PRODSQL `ReMics*`, LAML, reconcile, mail, and compare jobs are recorded
  disabled.
- The production pool SQL login/grants are not yet staged and tested.

Do not treat these recorded values as newly verified. A7–A12 contain the
required exports and tests.

## Unknown or still pending

- A3 corrected artifacts copied and post-correction A2 rerun
- A4 production DNS/SRV and AD-port tests from server 39
- A5 proven local-administrator recovery through actual RDP/console
- AWS console/SSM recovery and named snapshot/restore owner
- Password-store access outside the old Windows profile
- A6 Cursor/profile backup
- A7 IIS, bindings, app pools, tasks, ODBC, shares, NIC, and live `web.config`
  exports
- A8 complete current ACL export and approved post-join ACL matrix
- A9 scheduled-task recheck
- A10 SQL verification rerun
- A11 production pool login/grants
- A12 final configuration values
- A13 final data-refresh rehearsal
- A14 hard-freeze rehearsal
- A15 rollback owners/actions

## Incidental item to verify

During GPMC navigation, an Internet Explorer security prompt appeared and the
operator reported adding an MMC-related site/address. The exact entry and
security zone were not captured. This did not form part of the GPO import.
Before cutover, inspect the DC's IE trusted/local-intranet entries and remove
that addition if it was created solely for this session. Do not disable IE
Enhanced Security Configuration globally.
