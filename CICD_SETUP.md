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
- Repo variable `QUALITY_ENFORCE`: leave unset for the pilot (these report only); set `true` to make them block: Prettier, High analyzer findings, a changed LWC without a Jest test, a changed Flow without a FlowTest, a changed Flow with an element that has no fault path, Jest line coverage under 75%, and (after a deploy) a Flow with no FlowTest or under the flow coverage minimum. ESLint, Gitleaks, commitlint and a FlowTest that fails always block.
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

| Check                                                                                                                                  | Where                                                        | Needs the org | Script                   |
| -------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ | ------------- | ------------------------ |
| Changed LWC has a Jest test; changed Flow has a FlowTest file                                                                          | PR, job "Formatting, ESLint & Jest"                          | No            | `check-tests-present.sh` |
| Changed Flow: every Get/Create/Update/Delete Records, Action and Apex plug-in element has a fault path (before-save flows are skipped) | same job                                                     | No            | `check-flow-faults.py`   |
| Jest line coverage 75% (only when `QUALITY_ENFORCE=true`)                                                                              | same job                                                     | No            | in `pr-validate.yml`     |
| FlowTests run, then flow element coverage against `MIN_FLOW_COVERAGE`                                                                  | After the deploy in SIT, UAT and the Production quick-deploy | Yes           | `flow-checks.sh`         |

Flow tests cannot run on a PR: the new flow and its tests are not in the org until the merge deploys them. So that check runs after each deploy. A red run there does not undo the deploy; fix forward by PR.
A FlowTest file must be committed with the flow it tests. Flow coverage is read from the Tooling API (`FlowTestCoverage`, `FlowElementTestCoverage`).

## Tested / not tested

Tested: workflow syntax (actionlint, shellcheck), delta script with a Profile, permission set and deletion, ruleset loading (18 rules), scan gate, install, commitlint, Jest with no tests, Jest with the 75% threshold (pass and fail), `.forceignore` against every component in your four manifests, Gitleaks rules with fake secrets, the test-presence and fault-path scripts on a bad and a fixed change, and `flow-checks.sh` against a mock `sf` (pass, fail, under-coverage, no tests, no flows).
Not tested: anything against a Salesforce org or on GitHub runners, JWT login, a scan of the real repo history, and the real output of `sf flow run test`, the Tooling API flow coverage objects and a FlowTest XML (the script's flow commands follow a pipeline your developer tested).
