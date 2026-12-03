# Production-domain move — next-session handoff

Saved 2026-11-30 for pickup on 2026-12-01.

**Superseded for resume purposes:** use the exact Dec 2 stop point in
[prod-domain-move-next-session-2026-12-02.md](prod-domain-move-next-session-2026-12-02.md).
Do not restart at A1 or repeat the original A2/A3 investigation.

**Model used for this planning session:** GPT-5.6 Sol Medium.

Authoritative operator runbook: [prod-domain-move-cutover-runbook.md](prod-domain-move-cutover-runbook.md).

Current state:

- No domain join has started.
- Pre-join SQL work through item 5 is complete and verified.
- Runbook A1 and A2 passed on 2026-12-02. Preparation-plan items 1–6 are
  complete; do not repeat them unless conditions change.
- A2 reviewed evidence is
  `E:\DomainMoveEvidence\20261202-1211\A2-ProdDomainObjects-20261202-125113-reviewed.txt`.
- All new `ReMics*`, LAML, mail, reconcile, and TSIP compare jobs must remain disabled.
- Cutover remains **NO-GO** until the runbook Phase A/B checks pass.
- The largest unresolved blocker is the final development-`remicsdev` to PRODSQL-`ReMicsDev` data-refresh method.

## 22-step preparation plan

1. Create the restricted migration-evidence folder outside the repository.
2. Confirm `CLOUDMICSPROD\jscott` is enabled and still a Domain Admin.
3. Verify `CLOUDMICSPROD\IISReMicsSer`, its SID, enabled state, password policy, and group memberships.
4. Verify the pre-created `IIS-REMICS-PROD` computer is under the `MICS IIS` OU with no duplicate under `Computers`.
5. Verify the `MICS IIS Server Rights` GPO link and matching AD/SYSVOL computer-policy versions.
6. Verify `remicsdev.cloudmicsprod.ca` resolves to `10.0.0.39`.
7. Back up the GPO and generate/review its HTML report and complete User Rights Assignment lists.
8. From server 39, test production DNS/SRV records and required AD ports without changing the NIC.
9. Test the local Administrator through the actual RDP/console recovery path.
10. Confirm AWS console/SSM recovery and name the EC2 snapshot/restore owner.
11. Confirm the password store opens outside the current `CLOUDMICSDEV\jscott` profile.
12. Export the Cursor profile; back up Cursor/chat/agent data; push the repository; preserve the old Windows profile.
13. Export IIS configuration, bindings, app-pool settings, scheduled task XML, both ODBC registry views, shares, ACLs, NIC/DNS state, and the live `web.config` into restricted evidence storage.
14. Verify `\Remicsdev\Remicsdev Update Queue Local` remains disabled.
15. Build the exact post-join share/NTFS ACL matrix for `IISReMicsSer`, `SQLService`, and `SQLAgentService`.
16. Re-run read-only SQL verifies `00`, `00b`, `00c`, and `00d`; confirm queues and job enabled states.
17. Create, review, apply, and test an idempotent PRODSQL login/user/grants script for `CLOUDMICSPROD\IISReMicsSer`; verify it is not mapped into `micsprod`.
18. Settle every future `web.config` and DSN value, including production LDAP bind account, URLs, DSN driver/bitness, `Remote_server`, and `EmailRedirectAllTo`.
19. Define table-by-table source-of-truth and write the final data-refresh procedure.
20. Rehearse and time the final refresh against a disposable/resettable target; reconcile counts/checksums and overlay requirements.
21. Rehearse the hard freeze/quiescence checks: IIS stopped, task/jobs disabled, no active processing rows, stable queue and RelInbox counts.
22. Complete rollback actions, named owners, acceptance tests, go/no-go authority, and rollback deadline.

## Do not do during preparation

- Do not change server-39 NIC DNS.
- Do not join `cloudmicsprod`.
- Do not change the live DSN, `web.config`, or app-pool identity.
- Do not enable new SQL jobs or the update-queue task.
- Do not send production mail tests.
- Do not rerun the full clone against `ReMicsDev`.

## Recommended next work

Continue with runbook **A3**, then **A4**:

1. Back up the GPO and inspect its report and complete User Rights Assignment
   lists. Because the GPO was created by direct SYSVOL editing, do not treat
   matching version numbers alone as sufficient.
2. Test production AD/DNS reachability from server 39 without changing its
   configuration.

Save reviewed results in the current restricted evidence root before proceeding
to recovery/profile protection.
