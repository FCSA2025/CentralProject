# Production-domain move — A12 configuration decision sheet

Status: **IN PROGRESS — LDAP TEST AND SECURE-STORE CONFIRMATION PENDING**

Prepared from the live/repository configuration, A7 evidence, verified
production-domain inventory, and A11 SQL-login result. This document contains
no password or key value.

## Application and SQL values — settled

- `SQL_INSTANCE`: `WIN-P1HBPCLS6V4\PRODSQL`
- `DBName`: `remicsdev` (unchanged; resolves to case-insensitive
  `ReMicsDev`)
- `ODBC_DSN`: `remicsdev` (unchanged)
- `UseDbAuth`: `true` (unchanged)
- System DSN name: `remicsdev`
- DSN platform: 64-bit only
- DSN driver: `ODBC Driver 17 for SQL Server`
- DSN target server: `WIN-P1HBPCLS6V4\PRODSQL`
- DSN default database: `ReMicsDev`
- DSN authentication: Windows integrated; no SQL password stored in the DSN
- App pool: `remicsdevapp`, .NET 4, Classic pipeline, 32-bit disabled
- App-pool identity: `CLOUDMICSPROD\IISReMicsSer`
- `SiteType`: `remicsdev` (unchanged)
- `ProgDir`: `\develbat\` (unchanged)

A11 proved that `CLOUDMICSPROD\IISReMicsSer` is enabled in SQL Server, has the
verified SID, maps only into `ReMicsDev`, and can execute the required database
contract.

## Active Directory values — settled, test pending

- `ADDomain`: `CLOUDMICSPROD`
- `ADConnectionString`:
  `LDAP://WIN-BICBDCV88UR.cloudmicsprod.ca/CN=Users,DC=cloudmicsprod,DC=ca`
- `ADUser`: `CLOUDMICSPROD\IISReMicsSer`
- `ADKey`: never recorded here; retype from the approved password-store entry
  during cutover.

The operator selected the production app-pool identity for LDAP bind/search.
This is technically appropriate because the account is enabled, is only a
Domain Users member, and needs ordinary directory-read rights rather than
administrative or delegated AD rights. Do not grant Domain Admin, local
Administrator, or delegated directory control.

The `ADUser` and password appear in both the application settings/provider
configuration contract. Update both applicable live `web.config` locations
consistently while IIS is stopped. Do not copy the development-domain
credential.

Run the credentialed bind/search test from server 39 before approving A12:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
& 'E:\AIProjects\CentralProject\scripts\Test-ProdDomainMoveA12Ldap.ps1'
```

The script prompts with `Get-Credential`, keeps the password only in memory,
searches for the expected account under the exact configured search base,
checks SID `S-1-5-21-222493761-4099781843-3581977685-1321` and enabled state,
and writes only sanitized PASS/FAIL evidence. It uses DC IP `10.0.0.85`
pre-cutover because server 39 still uses old-domain DNS. Re-run the equivalent
test against the configured DC FQDN after the DNS/domain switch.

## Site identity values — settled

- `SiteName`: `http://remicsdev.cloudmicsprod.ca/mics/`
- `SiteNameLocal`: `http://remicsdev.cloudmicsprod.ca/mics/`
- `SiteDomain`: `remicsdev.cloudmicsprod.ca`
- `DevUrl`: `http://remicsdev.cloudmicsprod.ca/`
- `HelpUrl`: `http://remicsdev.cloudmicsprod.ca`
- `EmailRedirectAllTo`: `jscott@fcsa.ca` during the parallel/stabilization
  window
- `Remote_server`: `WIN-V9206VTNL3J.cloudmicsprod.ca` (live production IIS
  host at `10.0.0.104`)
- `EmailQueueTable`: `adm.t_EmailQueue_local` (unchanged)
- `EmailAttachStagingUncRoot`:
  `\\IIS-REMICS-PROD\MicsEmailStaging` (unchanged)
- `IISServerName`: `\\IIS-REMICS-PROD\REMICS-` (unchanged)

## Legacy cross-environment links — investigated and settled for cutover

Current values still point at `cloudmicsdev.ca`:

- `SiteNameRemote`: `http://remicstest.cloudmicsdev.ca/mics/`
- `TestUrl`: `http://remicstest.cloudmicsdev.ca/`
- `ProdUrl`: `http://remicsproddev.cloudmicsdev.ca/`
- `ProdUrl2`: `https://micsprod.cloudmicsdev.ca/`
- `ImportUrl`: `http://micsimport.cloudmicsdev.ca/`

Live IIS source inspection found these behaviors:

- `TestUrl` controls timeout/base-URL routing for a test-path deployment and
  several maintenance/release pages.
- `ProdUrl` controls timeout/base-URL fallback and production navigation links.
- `ProdUrl2` creates the alternate-site link on `login2.aspx`.
- `SiteNameRemote` and `ImportUrl` have no confirmed active consumer in the
  live source tree.
- `DevUrl` and `HelpUrl` are also active. They are not retained: both are set
  above to the new `remicsdev.cloudmicsprod.ca` site. `HelpUrl` feeds many
  catalogue, data-search, and help links. `DevUrl` also participates in
  release-environment branching.

Verification on 2026-12-03 found no safe replacement for the five retained
values:

- The old production/import names do not resolve.
- The old test name resolves locally to `127.0.0.1` but returns HTTP 503.
- Historical `mics.fcsa.ca`, `mics2.fcsa.ca`, `micsdev.fcsa.ca`,
  `micsdev1.fcsa.ca`, and `micstest1.fcsa.ca` all resolve to
  `198.41.29.36` and return HTTP 404 for `/mics/`.

Cutover decision: retain the five values exactly as-is to avoid inventing
targets or broadening the domain move into an application-routing change.
They are known nonfunctional dependencies, not inert metadata. Do not use the
alternate-site login, cross-environment navigation, or maintenance/release
functions that depend on them during stabilization. Repair and test those
features as a separate post-stabilization change.

Production DNS `10.0.0.85` resolves `remicsdev.cloudmicsprod.ca` to
`10.0.0.39`. A forced-host test reached local IIS and returned the expected
HTTP 302 login redirect. The hostname is intentionally not yet resolvable
through server 39's unchanged old-domain DNS.

## Credential-store readiness — confirmation pending

Before A12 can pass, confirm that an authorized operator can retrieve, without
the old Windows profile:

- The selected production LDAP bind credential (`ADUser` / `ADKey`).
- The `CLOUDMICSPROD\IISReMicsSer` app-pool password.

Record only the password-store entry names and the successful retrieval check;
never record either secret in this repository or evidence.

These are currently the same account/credential, but both application uses
must be updated and tested whenever it is rotated. Post-cutover rotation is
tracked separately as A17.

Secure-store handoff:

- Suggested entry label:
  `ReMics / cloudmicsprod / IISReMicsSer / temporary cutover`
- Entry saved and retrievable under local login: **PENDING OPERATOR ACTION**
- Do not substitute a project file, script, evidence file, Git commit, or chat
  transcript for the secure store.

## Cutover application boundary

Do not edit the live DSN, `web.config`, or app-pool identity during A12.
Apply all approved values together while IIS is stopped after the domain join.
Keep the A7 `web.config.before`, ODBC exports, and IIS backup as rollback
artifacts.

## Approval

- [x] Production LDAP bind identity approved.
- [x] Legacy cross-environment links investigated and disposition settled.
- [ ] Credentialed production LDAP bind/search test passes.
- [ ] LDAP/app-pool credential password-store entry is named and confirmed
      retrievable outside the old profile.
- [ ] Entire sanitized before/after configuration approved for cutover.
