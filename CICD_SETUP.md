# Catalyst CI/CD: pilot setup

## A. Before the first deploy

### A1. Profiles (incomplete in the baseline)

1. `Block_Coordinator.profile` has no `objectPermissions`, `fieldPermissions`, `classAccesses`, `pageAccesses` or `recordTypeVisibilities`. Do not deploy the current Profile files.
2. Build a retrieve manifest from **Production**, including managed package components:
   `sf project generate manifest --from-org <prod-alias> --include-packages managed --output-dir manifest --name profile-retrieve --metadata Profile PermissionSet CustomObject ApexClass ApexPage CustomApplication CustomTab Layout CustomPermission Flow ExternalDataSource`
   Check that standard objects such as `Account` and `Contact` are listed under `CustomObject`.
3. Retrieve into a temporary folder, then copy only `profiles/` and `permissionsets/` into `force-app/main/default/`:
   `sf project retrieve start -x manifest/profile-retrieve.xml -o <prod-alias> --output-dir temp-prod`
4. Review the diff. Check `loginIpRanges`, `loginHours` and `userPermissions`: a Profile deploy applies them to the target org.
5. Permission sets retrieve in full (API 40 and later), so they only need this refresh to pick up changes made since the baseline. A deploy replaces the permission set in the target org.
6. Freeze manual Profile and permission set changes in Production from this point, or repeat the retrieve before each release.

### A2. APF components on managed objects (excluded by the old `.forceignore`)

The old `**/hed__*` rules also excluded 853 components: 638 custom fields, 80 validation rules, 55 list views, 32 quick actions, 24 buttons/links, 16 record types, 5 compact layouts and 3 field sets.

1. See what is in the repo today: `git ls-files "force-app/main/default/objects/hed__*"`
2. Add the new `.forceignore`, then retrieve from Production:
   `sf project retrieve start -x manifest/managed-object-custom.xml -o <prod-alias>`
3. Scan and review before committing. The list comes from your 12-day-old manifests, so newer components are not in it.

### A3. Secrets

The old Gitleaks custom metadata rule never matched field names ending in `__c`, which every real credential field does.

1. After adding the new `.gitleaks.toml`, scan the whole history: `gitleaks git --config .gitleaks.toml --redact .`
2. Confirm the AWS keys noted in the baseline runbook have been rotated.
3. Merge the new config into `develop`, `uat` and `main`: PR validation reads the rules from the target branch.

## B. Apply this package

1. Copy the files into the repo (same paths). Remove the old workflow files they replace.
   This includes `.forceignore`, `.gitleaks.toml` and `.gitignore`. If `ci/setup-pipelines` was already merged, its workflows are the ones to replace.
2. `package.json` and `package-lock.json` drop `sfdx-git-delta`, which made `npm ci` fail. CI installs it as a CLI plugin.
3. The new `.gitignore` also blocks the four credential custom metadata types, `temp-prod/`, local Claude settings and seed CSVs.

## C. GitHub settings

| Environment  | Org                   | Deployment branches                                  |
| ------------ | --------------------- | ---------------------------------------------------- |
| `sit`        | SIT developer sandbox | develop, uat, main and PR refs (`refs/pull/*/merge`) |
| `uat`        | Practice (pilot)      | uat and PR refs (`refs/pull/*/merge`)                |
| `production` | Catalyst Production   | **main only**                                        |

Per environment: secrets `SF_CLIENT_ID` (the External Client App consumer key), `SF_USERNAME`, `SF_JWT_PRIVATE_KEY`; variable `SF_INSTANCE_URL`; optional `SF_TEST_LEVEL` (`RunLocalTests`, the default, or `RunAllTestsInOrg`; `RunSpecifiedTests` is not supported).

- Set `SF_INSTANCE_URL` to the org's **My Domain URL**: `https://<domain>.my.salesforce.com` for Production, `https://<domain>--<sandbox>.sandbox.my.salesforce.com` for a sandbox. Do not use `login.salesforce.com` or `test.salesforce.com`: a community report says they fail as the JWT audience (not confirmed in Salesforce documentation), and the CLI documentation uses the My Domain URL in its sandbox example.
- Create one **External Client App** per org (new Connected Apps are disabled by default since Spring '26): JWT bearer flow on, certificate uploaded, Permitted Users = "Admin approved users are pre-authorized", and the integration user's profile or permission set added.

- Use a **separate key pair and External Client App for Production**. A shared key would let anyone who obtains the sandbox secret log in to Production.
- `production` also needs variable `PROD_DEPLOYERS`: GitHub usernames separated by spaces.
- Repo variable `QUALITY_ENFORCE`: leave unset for the pilot (these report only); set `true` to make them block: Prettier, High analyzer findings, a changed LWC without a Jest test, a changed Flow without a FlowTest, a changed Flow with an element that has no fault path, Jest line coverage under 75%. ESLint, Gitleaks and commitlint always block. After a deploy, flow checks never block (see section F): a failing FlowTest turns that step red only when this is `true`.
- Optional repo variable `FLOW_ENFORCE`: its own switch for the three Flow checks (changed Flow has a FlowTest, changed Flow has fault paths, and a failing FlowTest after a deploy). Unset it follows `QUALITY_ENFORCE`. Set `false` to keep Flow checks report-only while everything else blocks, or `true` to block on Flows only. Flow coverage never blocks.
- Optional repo variable `MIN_FLOW_COVERAGE` (default `75`): minimum flow element coverage in percent.
- Branch protection on `develop`, `uat`, `main`: require a PR and the check **Final PR Quality Gate**.
- On `main` also require code-owner review. In `.github/CODEOWNERS`, replace the current single team with an ICT-only team:
  `* @ICT-AzimPremjiFoundationForDevelopment/<ict-team>`

## D. Seed the deployed markers (one time, on the commit each org already matches)

    git tag deployed/sit <sha>
    git tag deployed/uat <sha>
    git tag deployed/production <sha>
    git push origin deployed/sit deployed/uat deployed/production

## E. Production release

1. Actions > Deploy to Production > branch `main`, step `validate`. Note the job ID in the run summary.
2. Run again with step `quick-deploy` and that job ID (valid for 10 days).

## F. Test checks

| Check                                                                                                                                   | Where                                                        | Needs the org | Script                   |
| --------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ | ------------- | ------------------------ |
| Changed LWC has a Jest test (`QUALITY_ENFORCE`); changed Flow has a FlowTest file (`FLOW_ENFORCE`)                                      | PR, job "Formatting, ESLint & Jest"                          | No            | `check-tests-present.sh` |
| Changed Flow: every Get/Create/Update/Delete Records, Action and Apex plug-in element has a fault path (before-save flows are skipped)  | same job                                                     | No            | `check-flow-faults.py`   |
| Jest line coverage 75% (only when `QUALITY_ENFORCE=true`)                                                                               | same job                                                     | No            | in `pr-validate.yml`     |
| FlowTests run, then flow element coverage against `MIN_FLOW_COVERAGE` (elements reached only through a fault connector are not counted) | After the deploy in SIT, UAT and the Production quick-deploy | Yes           | `flow-checks.sh`         |

Flow tests cannot run on a PR: the new flow and its tests are not in the org until the merge deploys them. So that check runs after each deploy. The deploy has already succeeded when they run, so a missing FlowTest or low coverage is only a warning (a missing FlowTest is blocked before the merge by the PR check when `QUALITY_ENFORCE=true`). A failing FlowTest is a warning too, and turns that step red only when `FLOW_ENFORCE` (else `QUALITY_ENFORCE`) is `true`. Either way the deploy step stays green and the step is named "after the deploy". Fix forward by PR.
A FlowTest file must be committed with the flow it tests. Flow coverage is read from the Tooling API (`FlowTestCoverage`, `FlowElementTestCoverage`).

## G. Certificate expiry check

`cert-expiry.yml` runs every Monday (and on demand) and fails when a JWT certificate expires within 30 days or has expired.
GitHub cannot read a certificate's expiry from a private-key secret, so register the PUBLIC certificate of each org as a repo variable (never the key):

    gh variable set SF_JWT_CERT_SIT        < ~/sf-jwt/sit.crt
    gh variable set SF_JWT_CERT_UAT        < ~/sf-jwt/uat.crt
    gh variable set SF_JWT_CERT_PRODUCTION < ~/sf-jwt/production.crt

Optional repo variable `CERT_WARN_DAYS` (default 30). A failed scheduled run emails the person who last changed the schedule, and a variable that is not set only produces a warning.
Scheduled workflows run on the default branch only, and GitHub pauses them in a public repo after 60 days without repo activity.
On renewal: new key pair and certificate, upload the certificate to the External Client App, update `SF_JWT_PRIVATE_KEY` and the matching `SF_JWT_CERT_*` variable.

## H. Reports and monitoring

- **Run summary.** Every job writes a results table to the run page (Actions, open the run, Summary): what passed, what is report-only, what blocks. Code Analyzer adds a findings table, Jest adds coverage totals, deploys add "N components deployed", flow checks add a per-flow table. No download is needed to read them.
- **Artifacts, kept 14 days.** `code-analyzer-report` (one HTML file, opens in any browser) and `jest-coverage` (zip of the HTML coverage report; open `lcov-report/index.html`). Artifacts need repo access to download, so for a reviewer without it, copy the summary tables.
- **`pipeline-alert.yml`.** After every SIT, UAT and Production deployment and every certificate check it comments on the merged PR (for SIT and UAT) and, on failure, opens one `pipeline-failure` issue per workflow and branch, updates it on a repeat failure, and closes it when a later run succeeds. Merging a PR only means the branch changed; the deployment starts afterwards, so this is where its result is reported. It needs Issues enabled on the repo and only fires once the file is on the default branch (`main`).
- Notifications: turn on "Actions" notifications (Settings, Notifications) for the people who own the pipeline, and watch the repo for issues. Posting to Teams or Slack is a later step.

## Tested / not tested

Tested: job summary scripts, Jest coverage reporters and summary, Code Analyzer with two output files (JSON and HTML) and its summary, fault-aware flow coverage, certificate expiry script with real certificates (valid, 20 days, expired, unreadable, unset), workflow syntax (actionlint, shellcheck), delta script with a Profile, permission set and deletion, ruleset loading (18 rules), scan gate, install, commitlint, Jest with no tests, Jest with the 75% threshold (pass and fail), `.forceignore` against every component in your four manifests, Gitleaks rules with fake secrets, the test-presence and fault-path scripts on a bad and a fixed change, and `flow-checks.sh` against a mock `sf` (pass, fail, under-coverage, no tests, no flows).
Not tested: anything against a Salesforce org or on GitHub runners (including `pipeline-alert.yml`, which can only run on GitHub, and the artifact uploads), JWT login, a scan of the real repo history, and the real output of `sf flow run test`, the Tooling API flow coverage objects and a FlowTest XML (the script's flow commands follow a pipeline your developer tested).
