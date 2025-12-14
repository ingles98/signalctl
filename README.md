# signalctl

**signalctl** is a lightweight, GitHub-based signaling framework for your home server or lab environment. It polls a JSON file in a private GitHub repository and triggers scripts (hooks) on state changes. Designed to keep your server outbound-only with no exposed services, it is ideal for controlling VPNs, backups, maintenance modes, and other automation signals.

---

## Features

* Polls a GitHub JSON file for signals.
* Executes scripts only when a signal state changes.
* Modular hook system: one script per signal-state.
* Optional logging to console and `journalctl`.
* Supports systemd service + timer for automated polling.
* Safe uninstall with optional `--keep-hooks`.
* Fully extensible for custom signals.

---

## JSON Format

Create a `signals.json` file in your private GitHub repository:

```json
{
  "version": 1,
  "signals": {
    "vpn": "off",
    "maintenance": "on"
  }
}
```

* **`version`**: schema version (currently 1).
* **`signals`**: key-value pairs of signal names and states.

---

## Installation

```bash
chmod +x signalctl.sh
sudo ./signalctl.sh install <github_user> <repo> <github_token>
```

* `<github_user>`: GitHub username or organization.
* `<repo>`: Private repository containing `signals.json`.
* `<github_token>`: Personal access token with read-only access to the repo.

The script will:

* Install dependencies (`curl` and `jq`).
* Create directories:

  * `/usr/local/lib/signalctl` for scripts and hooks.
  * `/etc/signalctl` for configuration and state storage.
* Set up `signalctl-run` in `/usr/local/bin`.
* Install systemd service + timer for polling.

---

## Usage

### Run manually

```bash
signalctl-run
```

### Watch logs

```bash
journalctl -u signalctl.service -f
```

---

### Uninstall

* Remove everything including hooks:

```bash
sudo ./signalctl.sh uninstall
```

* Remove all but keep hooks:

```bash
sudo ./signalctl.sh uninstall --keep-hooks
```

---

## Hooks

Hooks define what happens when a signal changes state. They are organized as:

```
/usr/local/lib/signalctl/hooks/<signal>/<state>.sh
```

Example for `vpn` signal:

* `/usr/local/lib/signalctl/hooks/vpn/on.sh`:

```bash
#!/bin/bash
systemctl start wg-quick@wg0
```

* `/usr/local/lib/signalctl/hooks/vpn/off.sh`:

```bash
#!/bin/bash
systemctl stop wg-quick@wg0
```

Make sure all hook scripts are executable:

```bash
chmod +x /usr/local/lib/signalctl/hooks/*/*.sh
```

You can add any new signals by creating a new folder in `hooks/` and adding state scripts.

---

## Logging

* All state changes, hook executions, and missing hooks are logged.
* Logs go to both stdout and `journalctl`:

```bash
journalctl -u signalctl.service -f
```

Example output:

```
[2025-12-14 14:23:01] Signal 'vpn' changed: off → on
[2025-12-14 14:23:01] Executing hook: /usr/local/lib/signalctl/hooks/vpn/on.sh
[2025-12-14 14:23:01] Hook 'vpn/on' executed successfully
[2025-12-14 14:23:01] State updated
```

---

## Example signals.json

```json
{
  "version": 1,
  "signals": {
    "vpn": "on",
    "backup": "start",
    "maintenance": "off"
  }
}
```

Hooks can be defined for any signal/state combination:

```
hooks/
 ├─ vpn/on.sh
 ├─ vpn/off.sh
 ├─ backup/start.sh
 ├─ backup/stop.sh
 └─ maintenance/on.sh
```

---

## Optional Features / Tips

* **Dry-run**: You can add a `--dry-run` flag (if implemented) in future updates to see which hooks would execute without actually running them.
* **Debug mode**: Logs additional info for troubleshooting.
* **ETag / API polling**: Using GitHub API ensures the latest state is always fetched with minimal caching delays.

---

## Security

* GitHub token should have **read-only access to the repo**.
* Hooks run as the user executing the script (usually root if installed system-wide).
* No inbound connections are required; polling is outbound-only.

---

## Extending

1. Add new signal:

```bash
mkdir -p /usr/local/lib/signalctl/hooks/<signal_name>
```

2. Add scripts for each possible state:

```bash
/usr/local/lib/signalctl/hooks/<signal_name>/<state>.sh
```

3. Ensure scripts are executable:

```bash
chmod +x /usr/local/lib/signalctl/hooks/<signal_name>/*.sh
```

The next polling cycle will automatically detect new signals and run hooks on state changes.

---

## License

MIT License — free to use, modify, and distribute.
