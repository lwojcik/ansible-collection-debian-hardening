# Working in this repository

This is the Ansible collection `lwojcik.debian_hardening`: hardening for Debian servers. It supports Debian 13 (trixie) and ansible-core 2.21 or newer. [README.md](README.md) describes how to use the roles.

## Layout

| Path | Contents |
|---|---|
| `roles/ssh` | SSH server settings and the optional user and port switch |
| `roles/firewall` | ufw through the standalone role `lwojcik.debian_ufw` |
| `roles/updates` | Automatic security updates |
| `roles/fail2ban` | An sshd jail for fail2ban |
| `roles/host_hardening` | Kernel, mount and boot hardening |
| `roles/auth_hardening` | sudo, login defaults and file permissions |
| `roles/auditing` | auditd, process accounting and the listening-port check |
| `roles/integrity` | SUID baseline and debsums |
| `extensions/molecule/default` | Molecule scenario that tests all roles in a systemd container |
| `tests` | Test scripts |
| `scripts/release.sh` | Releases a new version, configured by `cliff.toml` |

Variables share the `hardening_` prefix across roles. Treat renaming or removing a role or variable as a breaking change.

## Checks

Install the tools into a virtual environment (CI uses Python 3.14):

```sh
pip install -r requirements-test.txt
```

| Command | Checks | Needs |
|---|---|---|
| `ansible-lint` | Ansible and YAML | |
| `shellcheck --shell=sh .githooks/commit-msg tests/*.sh scripts/*.sh roles/ssh/files/ssh-rollback` | Shell scripts | |
| `tests/galaxy_import.sh` | The built collection passes the Galaxy importer | |
| `tests/molecule.sh` | Roles converge, are idempotent and behave as expected | Docker with privileged containers, `rsync` |

Run the first three for any change, and `tests/molecule.sh` when a role or the scenario changes.

## Conventions

- Commit messages and pull request titles follow [Conventional Commits](https://www.conventionalcommits.org/). To check commits locally, run `git config core.hooksPath .githooks`.
- The release and test scripts are POSIX `sh`.
- Tests run in AppVeyor (`.appveyor.yml`), on a Linux virtual machine with Docker. GitHub Actions checks commit messages and pull request titles, and runs releases.
- Containers cannot apply sysctls, swap or audit rules, so the roles skip those there. Check them on a real server.
- In `verify.yml`, start the name of each `assert` task with "Assert": those tasks become the test results in AppVeyor.
- A check that is expected to fail goes in `side_effect.yml`, which runs without the JUnit report.

## When changing things

- **The `ssh` role:** a mistake locks people out. `side_effect.yml` runs the switch over real SSH inside the container; keep it passing.
- **The `lwojcik.debian_ufw` version:** update `extensions/molecule/requirements.yml` and `README.md`.
- **A role variable:** update the role's `defaults/main.yml`, its `meta/argument_specs.yml` and the root `README.md`.
- **Role behaviour:** cover it in `extensions/molecule/default`.
- **A task:** the roles must run with `--check`, before and after hardening. Give a `command` task that only reads `check_mode: false`, and skip a task that needs what an earlier one would only install in a real run. `tests/molecule.sh` checks both.
- **A new file that users of the collection do not need:** add it to `build_ignore` in `galaxy.yml`.

## Releasing

Do not edit the version or `CHANGELOG.md` by hand. Run the Release workflow on `main`, from the Actions tab or with `gh workflow run release.yml`. It requires the AppVeyor tests to have passed on that commit. `scripts/release.sh` then picks the version from the commits since the last tag, updates `galaxy.yml`, `README.md` and `CHANGELOG.md`, pushes the commit and tag, creates the GitHub release and publishes to Ansible Galaxy. If it fails, re-run the failed job.

- `feat` bumps the minor version. `fix`, `perf`, `refactor`, `revert` and `docs` bump the patch version. Other types alone do not cause a release.
- A breaking change (`!` or a `BREAKING CHANGE:` footer) bumps the minor version before 1.0.0, and the major version after.
- To preview, run `pip install -r requirements-release.txt`, then `scripts/release.sh --dry-run`.

The workflow needs two repository secrets:

- `GALAXY_API_KEY`, to publish to Ansible Galaxy.
- `RELEASE_TOKEN`, to push the release commit and tag to `main`: a fine-grained personal access token of a repository admin, with read and write access to this repository's contents. The `main` ruleset must list Repository admin as a bypass actor, because the release commit has no status checks yet.
