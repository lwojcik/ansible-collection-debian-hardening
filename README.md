# lwojcik.debian_hardening

[![Build status](https://ci.appveyor.com/api/projects/status/f478l7bsjdmbmsvw/branch/main?svg=true)](https://ci.appveyor.com/project/lwojcik/ansible-collection-debian-hardening/branch/main)

Hardening for Debian servers, in eight roles that you can use together or one by one. Supported: Debian 13 (trixie), ansible-core 2.21 or newer.

It does hardening only: it secures the server and its access, and leaves out what you run on it, such as web servers, databases, backups and log shipping.

## Install

In `requirements.yml`:

```yaml
collections:
  - name: lwojcik.debian_hardening
    version: 0.3.0
roles:
  - name: lwojcik.debian_ufw
    version: v0.2.2
```

Then `ansible-galaxy install -r requirements.yml`. The `lwojcik.debian_ufw` role is what the `firewall` role uses; a collection cannot install it for you.

## Use

```yaml
- name: Harden the server
  hosts: all
  become: true
  vars:
    hardening_ssh_allow_users: [admin]
    hardening_proc_group_members: [admin]
    hardening_trusted_ips: ["203.0.113.7"]
  pre_tasks:
    - name: Update the package lists
      ansible.builtin.apt:
        update_cache: true
  roles:
    - lwojcik.debian_hardening.ssh
    - lwojcik.debian_hardening.firewall
    - lwojcik.debian_hardening.updates
    - lwojcik.debian_hardening.fail2ban
    - lwojcik.debian_hardening.host_hardening
    - lwojcik.debian_hardening.auditing
    - lwojcik.debian_hardening.integrity
    # Last, so that it also covers what the other roles install.
    - lwojcik.debian_hardening.auth_hardening
```

The defaults change how the server behaves, so read the tables below first. In particular, SSH accepts only ed25519 keys and no root logins, incoming connections other than SSH are blocked, it reboots at 04:00 when a security update needs it, only root may use cron, only the `sudo` group may run `su`, and users cannot see each other's processes.

To preview a run, use `ansible-playbook --check --diff`. The preview is partial on a server that is not hardened yet:

- Steps that need a package the run would install are skipped.
- The preview does not show whether ufw would be turned on or reloaded.
- The `ssh` role skips the [user and port switch](#switching-the-user-port-or-both).

A check run does not update the package lists, so they must already be there.

## Shared variables

| Variable | Default | Meaning |
|---|---|---|
| `hardening_ssh_ports` | `[22]` | Ports of the SSH server, used by `ssh`, `firewall`, `fail2ban` and the listening-port check |
| `hardening_trusted_ips` | `[]` | Addresses the firewall always lets in and fail2ban never bans. Add the ones you connect from |

## Roles

### `ssh`

Key-only logins, no root, an ed25519 host key, modern algorithms and no forwarding. It writes `/etc/ssh/sshd_config.d/01-hardening.conf`.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_ssh_enabled` | `true` | `false` makes the role do nothing |
| `hardening_ssh_allow_users` | `[]` | Users who may log in; empty allows every user |
| `hardening_ssh_permit_root_login` | `false` | Let root log in with a key |
| `hardening_ssh_password_authentication` | `false` | Allow password logins |
| `hardening_ssh_key_types` | ed25519 | Accepted key algorithms. Add `rsa-sha2-512` and `rsa-sha2-256` for RSA keys |
| `hardening_ssh_max_auth_tries` | `2` | Failed login attempts per connection. Each key the client offers counts, so raise it if your SSH agent holds several keys |
| `hardening_ssh_allow_tcp_forwarding` | `"no"` | `"local"` allows `ssh -L` tunnels |
| `hardening_ssh_max_sessions` | `2` | Sessions per connection |
| `hardening_ssh_banner` | `""` | Text shown before login |
| `hardening_ssh_check_lockout` | `true` | Stop before a change that would lock you out |
| `hardening_ssh_login_user` | `""` | The user you log in as, if not the one Ansible connects with |

With `hardening_ssh_password_authentication: true`, the collection adds no password policy or account lockout, so only the `fail2ban` role slows down guessing. Use it, and strong passwords.

The server offers only its ed25519 host key, so a client that knows another of its keys warns once.

Before changing anything, the role checks that your login user stays allowed and has an accepted key in `~/.ssh/authorized_keys`, and that one of `hardening_ssh_ports` is a port sshd listens on now.

To change only the port, list both ports, run, connect on the new one, then remove the old one and run again. Or use the switch below.

#### Switching the user, port or both

With `hardening_ssh_switch: true`, one run moves your connection to another user, another port or both, and checks that the new login works before closing the old one. A typical use is a new server where you start as `root` on port 22. To move only the port, set `hardening_ssh_switch_user` to the user you already connect as. The role does not create or rename users: the user must exist, have your key and be able to use `sudo`.

```yaml
- name: Harden a new server
  hosts: all
  become: true
  vars:
    hardening_ssh_ports: [2222]
    hardening_ssh_allow_users: [admin]
    hardening_ssh_switch: true
    hardening_ssh_switch_user: admin
  pre_tasks:
    - name: Update the package lists
      ansible.builtin.apt:
        update_cache: true
  roles:
    - lwojcik.debian_hardening.ssh
```

The role listens on both ports, logs in as that user on the new port from your machine, applies the hardened settings, tests them and closes the old port. If it stops before the new login works, a timer restores `/etc/ssh` and turns ufw off after 10 minutes, so keep your provider's console at hand anyway.

Once you connect as that user on that port, the switch does nothing more, so later runs only apply the settings.

Afterwards, set the new user and port in your inventory; the role changes them only for the current run. `ansible_host`, `ansible_user` and `ansible_port` must describe the connection you start with.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_ssh_switch` | `false` | Switch the user, port or both in this run |
| `hardening_ssh_switch_user` | `""` | The user to connect as afterwards |
| `hardening_ssh_switch_private_key` | `""` | That user's private key; empty uses your default keys or the SSH agent |
| `hardening_ssh_switch_become_password` | `""` | Sudo password; asked for when needed |
| `hardening_ssh_switch_rollback_minutes` | `10` | Time before an unfinished switch is rolled back |
| `hardening_ssh_switch_firewall` | `true` | Open both ports with the `firewall` role; `false` if you manage the firewall yourself |

### `firewall`

A ufw firewall through [lwojcik.debian_ufw](https://github.com/lwojcik/ansible-role-debian-ufw): incoming connections are dropped except SSH and the ports you list.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_firewall_enabled` | `true` | `false` makes the role do nothing |
| `hardening_firewall_allowed_tcp_ports` | `[]` | TCP ports open to everyone |
| `hardening_firewall_allowed_udp_ports` | `[]` | UDP ports open to everyone |
| `hardening_firewall_ssh_limit` | `true` | Rate-limit new SSH connections |
| `hardening_firewall_logging` | `""` | `off`, `low`, `medium`, `high` or `full`; empty keeps ufw's `low` |
| `hardening_firewall_restrict_egress` | `false` | Drop outgoing connections except to the ports below |
| `hardening_firewall_allowed_egress_tcp_ports` | `[80, 443]` | Add your mail port if the server sends mail |
| `hardening_firewall_allowed_egress_udp_ports` | `[53, 123]` | DNS and time |
| `hardening_firewall_block_metadata` | `true` | Block the provider's metadata service for all but root |
| `hardening_firewall_docker` | `false` | Keep published container ports closed to the outside |
| `hardening_firewall_comment_prefix` | `ansible` | Starts the comment of every rule |

### `updates`

Installs security updates automatically with unattended-upgrades.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_updates_enabled` | `true` | `false` makes the role do nothing |
| `hardening_reboot` | `true` | Reboot when an update needs it |
| `hardening_reboot_time` | `"04:00"` | Time of that reboot, on the server's clock |
| `hardening_updates_mail` | `""` | Address for reports of installed or failed updates. Needs a `mail` command on the server |

### `fail2ban`

Bans addresses that keep failing to log in over SSH.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_fail2ban_enabled` | `true` | `false` makes the role do nothing |
| `hardening_fail2ban_bantime` | `1h` | How long an address stays banned |
| `hardening_fail2ban_findtime` | `10m` | Window in which failures are counted |
| `hardening_fail2ban_maxretry` | `3` | Failures before a ban |

It also uses `hardening_ssh_ports` and `hardening_trusted_ips`.

### `host_hardening`

Kernel and network settings, swap, journal size, mount options, `/proc` visibility, unneeded kernel modules, core dumps and cloud-init.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_sysctl_enabled` | `true` | Apply the kernel and network settings |
| `hardening_sysctl_extra` | `{}` | More sysctl settings, or other values for the role's own |
| `hardening_ignore_router_advertisements` | `false` | Stop IPv6 router advertisements. Only for static IPv6 addresses |
| `hardening_swap_enabled` | `true` | Add a swap file where there is no swap |
| `hardening_swap_file_size_mb` | size of RAM, up to 2048 | Swap file size; `0` for none. The default is `0` above 4 GB of RAM |
| `hardening_journal_max_use` | `500M` | Largest size of the journal. `""` leaves journald alone |
| `hardening_mounts_enabled` | `true` | Harden `/dev/shm`, `/tmp`, `/var/tmp` and `/proc` |
| `hardening_tmp_size` | `1G` | Size of the `/tmp` tmpfs, which counts against RAM |
| `hardening_tmp_noexec` | `false` | Mount `/tmp` and `/var/tmp` `noexec`. Can break installers |
| `hardening_proc_hidepid` | `true` | Hide other users' processes in `/proc` |
| `hardening_proc_group_members` | `[]` | Existing users who still see every process |
| `hardening_kernel_modules_enabled` | `true` | Block unneeded kernel modules |
| `hardening_blacklisted_modules` | [see defaults](roles/host_hardening/defaults/main.yml) | The modules to block, including `usb-storage` and `bluetooth` |
| `hardening_coredump_enabled` | `true` | Turn off core dumps |
| `hardening_cloud_init_enabled` | `true` | Keep cloud-init from undoing SSH and hostname settings |

IP forwarding is left alone, so Docker keeps working.

Router advertisements are accepted unless you set `hardening_ignore_router_advertisements: true`. Many providers hand out the IPv6 address and default route through them, so ignoring them can cut IPv6 later, for example after a reboot. Turn it on if your IPv6 address is configured statically. Where `systemd-networkd` manages the network, it handles advertisements itself and this setting may have no effect; set `IPv6AcceptRA=no` in the network configuration instead.

`hidepid` is applied with an exemption for `systemd-logind`, which systemd does not officially support. A monitoring agent or another service that needs to see every process must be added to the `procview` group, or set `hardening_proc_hidepid: false`.

### `auth_hardening`

sudo and login defaults, permissions of sensitive files, and a check that no account has an empty password. Run it after the other roles.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_sudo_pam_enabled` | `true` | Harden sudo, `su` and login defaults |
| `hardening_restrict_su` | `true` | Only root and the `sudo` group may run `su` |
| `hardening_umask` | `"027"` | Umask for new files |
| `hardening_shell_timeout` | `900` | Seconds before an idle shell closes; `0` for never |
| `hardening_permissions_enabled` | `true` | Restrict `sshd_config`, `/root`, the GRUB configuration and cron |
| `hardening_install_cron` | `true` | Install cron (without recommended packages, which include a mail server), so its files are restricted too |
| `hardening_restrict_cron` | `true` | Only root may use cron and at |

### `auditing`

auditd with a small ruleset, process accounting, an AppArmor check and a check of what listens on the network.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_auditd_enabled` | `true` | Set up auditd and its rules |
| `hardening_auditd_log_group` | `""` | Group that may read the audit log, such as `adm` for a log shipper |
| `hardening_accounting_enabled` | `true` | Record process accounting and system statistics |
| `hardening_listeners_enabled` | `true` | Check what listens on the network |
| `hardening_fail_on_unexpected_listeners` | `false` | Fail the play, not just report, when an unlisted port listens publicly |
| `hardening_allowed_listening_tcp_ports` | the SSH ports | TCP ports that may listen publicly |
| `hardening_allowed_listening_udp_ports` | `[68]` | UDP ports that may listen publicly |

### `integrity`

Removes unneeded SUID bits, warns when the set of SUID programs changes and checks installed files with debsums.

| Variable | Default | Meaning |
|---|---|---|
| `hardening_suid_enabled` | `true` | Strip SUID bits and keep a baseline |
| `hardening_suid_strip` | `["/usr/bin/chfn", "/usr/bin/chsh"]` | Programs that lose their SUID bit |
| `hardening_suid_rebaseline` | `false` | Accept the current SUID programs as the baseline |
| `hardening_scanners_enabled` | `true` | Check installed files with debsums |
| `hardening_debsums_calendar` | `weekly` | When to check (systemd `OnCalendar`) |
| `hardening_debsums_alert_command` | `""` | Shell command that gets the changed files on its input |
| `hardening_debsums_success_command` | `""` | Shell command that runs after a clean check |

The results are in the journal: `journalctl -t debsums-check`.

## Going further

The collection stops at hardening. These standalone roles help you spot more problems, hear about them and recover from them.

More checks:

- [lwojcik.debian_aide](https://github.com/lwojcik/ansible-role-debian-aide): daily file integrity checks with AIDE.
- [lwojcik.debian_chkrootkit](https://github.com/lwojcik/ansible-role-debian-chkrootkit): daily rootkit scans that tell you about new findings.
- [lwojcik.debian_lynis](https://github.com/lwojcik/ansible-role-debian-lynis): security audits with Lynis.

Running the server:

- [lwojcik.msmtp](https://github.com/lwojcik/ansible-role-msmtp): send the server's mail through an SMTP relay, for reports and alerts.
- [lwojcik.restic](https://github.com/lwojcik/ansible-role-restic): daily backups to any restic repository.
- [lwojcik.alloy](https://github.com/lwojcik/ansible-role-alloy): ship the journal and log files to Grafana Loki. Set `hardening_auditd_log_group` if it should read the audit log.

## Comparison with devsec.hardening

[devsec.hardening](https://github.com/dev-sec/ansible-collection-hardening) is an established hardening collection. I looked at it and decided to build my own.

If you need to meet the DevSec InSpec baselines, devsec.hardening is built for that. This collection picks its settings for a Debian server running your own services, including Docker. To see where a server differs from the baselines, run [lwojcik.debian_security_audit](https://github.com/lwojcik/ansible-role-debian-security-audit).

Besides this collection supporting only Debian, the main differences are:

| | devsec.hardening | This collection |
|---|---|---|
| Services hardened | OS, SSH, nginx, MySQL | OS and SSH. No web servers or databases, so harden those where you deploy them |
| Accounts | Password policy, lockout and ageing | sudo, `su`, umask and idle timeout. No password policy, lockout or ageing, because SSH logins use keys by default |
| Also includes | Package removal and SELinux settings | Firewall, automatic updates, fail2ban, audit rules, process accounting, listening-port check, SUID baseline and debsums |
| SSH | DevSec's lists of algorithms and host keys | Only newer algorithms, such as ML-KEM key exchange, and only an ed25519 host key. Stricter limits, such as 2 sessions per connection and 20 seconds to log in |
| IP forwarding | Turned off by default | Left as it is, so Docker and VPNs keep working |
| IPv6 router advertisements | Ignored by default | Ignored only if asked |
| `su` | Executable by root only, by default | Executable by root and the `sudo` group only |
| `/proc` | Hides processes by default, with no exempt group | Hides processes by default, with an exemption for `systemd-logind` and users you choose |

Running both on one server makes them overlap on SSH, sysctl, kernel modules, core dumps and mounts. If you do, turn one side off for each.

## License

[MIT](LICENSE)
