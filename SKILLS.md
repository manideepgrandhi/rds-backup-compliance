# SKILLS.md - rds-backup-compliance

Repeatable tasks for this repository. The rules in [AGENTS.md](AGENTS.md) apply to every task: plan first and wait for "go", PRs only, no merge or release without approval, no deletions without approval, commit as Manideep Grandhi.

## 1. Add or change a compliance rule or conf setting

1. Plan the change in 5 lines or fewer and wait for "go". For a report or UI change, show a mock sample first (task 3).
2. **Settings file:** add or change the key in `rds_backup_compliance_report.conf`, with a `##` note saying what it does and what an empty value means.
3. **Script:** in `rds_backup_compliance_report.sh`:
   - read the key in `set_opt` / `load_config`, and validate it (`int_ok`, `dow_ok`, ...);
   - add a CLI option in `parse_args` and a help line in `usage`, if it should be overridable;
   - pass it to `lib/backup.jq` through `cfg_json` (jq has no fallbacks, so every key must be passed);
   - show it in `--check-config`.
4. **Logic and output:** change `lib/backup.jq`; if the HTML report shows it, change `lib/backup_page.js`; if the e-mail shows it, change `lib/alert_email.jq`. Keep HTML, CSV, text and e-mail the same.
5. **Simulator:** mirror the rule in `docs/rds_compliance_simulator.html` (and its Settings reference tab). `tests/simulator_parity.js` must still pass.
6. **Docs:** update `README.md` (most-used settings, if relevant), `REFERENCE.md` (settings file section) and `EXAMPLES.md` (new example with sample output). Do not touch `CHANGELOG.md` or `whats-new/`.
7. **Tests:** add cases to `tests/run_tests.sh`; add mock servers with `MOCK_EXTRA` in `tests/mock/aws` if needed. The tests build `BASECONF` from the shipped conf, so a new key with a new default changes their behaviour unless `BASECONF` pins it. If a test checks an older tagged version, that version's conf must not contain the new key.
8. Run `bash tests/run_tests.sh` and `./rds_backup_compliance_report.sh --check-config`.
9. Open a PR and report the test counts.

## 2. Update exception handling

Format (`compliance_exceptions.conf`, or `--exceptions FILE`): one entry per line, all 5 fields required:

```text
account_id | identifier | scope | expires | reason
```

- `scope`: `all`, or backup types `daily`, `weekly`, `monthly`, `yearly` separated by commas. Legacy `backup` and `patch,backup` mean `all`; `patch` alone is ignored; `patch,<types>` covers those types.
- `expires`: `YYYY-MM-DD` (UTC), the last day it applies. A bad line, unknown value or duplicate stops the run with `file:line`.

Where the logic lives:

1. `load_exceptions` in `rds_backup_compliance_report.sh` reads and checks the file (field count, account, scope, date, duplicates) and builds the JSON list.
2. `lib/backup.jq` matches and applies entries: `exc_find`, `exc_eval`, `exc_covers`, `exc_bad`, `exc_apply`, `exc_label`, `exc_cols`, `exc_counts`, `exc_unmatched`.
3. `lib/backup_page.js` shows the exception column, filters and pop-up; `lib/alert_email.jq` builds the exceptions box.

Rules that must stay true (v1.14.0):

- An exception covers its backup types until the expiry date, not one failure.
- Only failures of covered types are excused. A server with a failure its exception does not cover stays NON-COMPLIANT in the HTML report (including the Non-compliant filter), the CSV (`exception` = `partial`) and the e-mail (NOT EXCUSED badge), and counts as non-compliant in the %, `--fail-on-noncompliant` and `--non-compliant-only`.
- A typed exception never excuses UNKNOWN.
- Flags: "expiring soon" (14 days or less), "no longer needed" (already compliant), "exception expired".
- The shipped `compliance_exceptions.conf` stays comments-only, or the test suite refuses to run.

Steps: plan and wait for "go"; show a mock sample; change the files above; keep `compliance_exceptions.conf` comments, `REFERENCE.md` (Compliance exceptions), `EXAMPLES.md` (examples 10 and its "Excuse only some backup types" example) and the README accurate; add tests (`tests/browser_exceptions.js` for the HTML); run `bash tests/run_tests.sh`; open a PR.

## 3. Make a local mock HTML report and alert e-mail for review

Use the mock AWS CLI, so no real AWS account is touched. Write output outside the repo.

```bash
cd /path/to/rds-backup-compliance
OUT=/workspace/rbc-review-mock; mkdir -p "$OUT/bin" "$OUT/reports"
cp tests/mock/aws "$OUT/bin/aws"
sed -e 's#^output-dir=.*#output-dir='"$OUT"'/reports#' -e 's#^log-file=.*#log-file=#' \
    -e 's#^keep-reports=.*#keep-reports=0#' rds_backup_compliance_report.conf > "$OUT/review.conf"
PATH="$OUT/bin:$PATH" MOCK_SCENARIO=fleet MOCK_EXTRA=exc_types \
  ./rds_backup_compliance_report.sh --config "$OUT/review.conf" -P prod -r us-east-1 -F html,csv
ls "$OUT/reports"
```

- `MOCK_EXTRA=exc_types` adds servers failing daily, monthly, and weekly + monthly, which is useful for exceptions. Other values: `due_rules`, `today_new`, `shop_rerun`.
- To show exceptions, copy `compliance_exceptions.conf` to `$OUT/exceptions.conf`, add uncommented lines there, and pass `--exceptions "$OUT/exceptions.conf"`. Do not edit the shipped file.
- To review the e-mail without sending it, look at how `tests/run_tests.sh` captures mail (the `fakemail` sendmail stub), or open the HTML report and check the same rows there.
- Show the HTML report and e-mail as screenshots or sample text before building the change.

## 4. Run and extend the Linux test suite

```bash
bash tests/run_tests.sh                 # -k keeps the temp output dir
SHOTS=/workspace/rbc-shots bash tests/run_tests.sh   # also save browser screenshots
node tests/simulator_parity.js          # simulator vs real script
python3 tests/validate_cli.py           # AWS field names
```

- Linux only for this tool.
- Browser checks need node, Chrome and `puppeteer-core` on `NODE_PATH` (for example `NODE_PATH=/home/box/.local/lib/node_modules`); otherwise they are skipped, which hides UI problems. Check the log for "skip" lines.
- Adding a test: follow the existing `chk` / `rowt` / `t` helpers in `tests/run_tests.sh`. Mock data comes from `tests/mock/aws`; add new servers under a new or existing `MOCK_EXTRA` value, with dates relative to `MOCK_NOW`.
- The suite checks that nothing was written into the repo ("nothing written into the repo").
- Read the last line: `passed N, failed M`. The known failure is `browser: row batches` (Export CSV check); anything else must be fixed.

## 5. Cut a new release

Only when Manideep says "release".

1. Check the merged features since the last tag: `git log --oneline vLAST..origin/main`.
2. On a branch such as `release/vX.Y.Z`, make the version bump PR:
   - `SCRIPT_VERSION="X.Y.Z"` in `rds_backup_compliance_report.sh`;
   - the version in the README title line (`rds_backup_compliance_report.sh` (vX.Y.Z)) and any other version mention that names the current release;
   - a new row at the bottom of the README "What's new" table: version, date, features;
   - `REFERENCE.md` only if its content changed.
   - Do not change `CHANGELOG.md` or `whats-new/`. Change only the current version; leave older "What's new" rows and version notes as they are.
3. Run `bash tests/run_tests.sh`, open the PR, and wait for merge approval.
4. After the merge, with approval: `git checkout main && git pull --ff-only`, then
   `git tag -a vX.Y.Z -m "vX.Y.Z" && git push origin vX.Y.Z`.
5. The tag starts `.github/workflows/release.yml`, which builds `rds-backup-compliance.zip` and its `.sha256` and publishes the GitHub release. Check it with `HOME=/home/box gh release view vX.Y.Z`.
6. Remind Manideep to install the new version on the jump box.
