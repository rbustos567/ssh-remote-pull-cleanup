# ssh-remote-pull-cleanup

A modular, configuration-driven Bash workflow to pull files from remote devices over SSH/SCP, remove transferred remote files and empty non-protected subdirectories, and optionally wake sleeping hosts before backing up and return them to sleep afterward.

## Features

- **Externalized `.conf` profiles:** Keep connection settings, paths, ping retries, power hooks, and protected base directories in separate configuration files per device (for example, laptops or Android devices running Termux).
- **Pre-flight availability check:** Retries `ping` before running remote `find` or `scp` operations and exits cleanly if the host is unreachable.
- **Conditional wake & sleep lifecycle:** Runs `WAKE_CMD` only when the initial ping check fails, re-verifies reachability, and executes `POST_WAKE_CMD` at the end only if the script woke the device.
- **Safe remote cleanup:** Deletes remote files only after `scp` exits with `0` and produces a non-empty local file, then removes empty remote directories except those listed in `BASE_DIRS`.
- **Daily timestamped logs:** Writes structured `INFO`, `WARN`, and `ERROR` entries to both stdout and a daily log file.

## Repository Structure

```text
.
├── pull_and_cleanup_remote.sh   # Main backup, cleanup, and power-management script
├── device_backup.conf           # Example device configuration profile
└── README.md

```

## Installation
1. Clone the repository:
```bash
   git clone https://github.com/rbustos567/ssh-remote-pull-cleanup.git
   cd sssh-remote-pull-cleanup
```
2. Make script executable:
```bash
   chmod +x pull_and_cleanup_remote.sh
```
3. Create one or more configuration files from the example template:
```bash
   cp device_backup.conf laptop.conf
   cp device_backup.conf phone.conf
```
4. Edit each .conf file with the target device's IP/port, SSH key path, REMOTE_ROOT, LOCAL_ROOT, LOG_DIR, BASE_DIRS, and optional WAKE_CMD / POST_WAKE_CMD values.

## Optional: Allow Non-Interactive Suspend via Polkit (Linux Targets)
If POST_WAKE_CMD runs systemctl suspend over SSH without a TTY, Polkit may deny the request unless authorized. On a Linux target (such as Fedora), you can add a Polkit rule for your SSH user:
```bash
    sudo tee /etc/polkit-1/rules.d/50-allow-suspend.rules >/dev/null <<'EOF'
    polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.login1.suspend" &&
            subject.user == "<remote_user>") {
            return polkit.Result.YES;
        }
    });
EOF
```

## Usage
Run the script with a specific configuration file path:
```bash
   ./pull_and_cleanup_remote.sh /path/to/laptop.conf
```
If no argument is passed, the script defaults to device_backup.conf in the script directory:
```bash
   ./pull_and_cleanup_remote.sh
```
Example Cron Schedule
Run daily at 02:00 AM with a device profile:
```bash
   0 2 * * * /path/to/ssh-remote-pull-cleanup/pull_and_cleanup_remote.sh /path/to/ssh-remote-pull-cleanup/laptop.conf
```

## Configuration Variables
- **DEVICE_USER:** Remote SSH username (Required).
- **DEVICE_IP:** Remote host IP address (Required).
- **DEVICE_PORT:** Remote SSH port (22 for standard SSH, 8022 for Termux) (Required).
- **SSH_KEY:** Path to the private SSH key on the controller (Required).
- **REMOTE_ROOT:** Remote staging directory to scan and pull from (Required).
- **LOCAL_ROOT:** Local destination directory on the controller (Required).
-  **LOG_DIR:** Directory where backup_YYYY-MM-DD.log files are written (Required).
-  **PING_RETRIES:** Number of ping attempts per availability check (Not required, default: 5).
-  **PING_WAIT_SEC:** Seconds to wait between ping retries (Not required, default: 3).
-  **WAKE_CMD:** Command run if the initial ping check fails (e.g., wakeonlan AA:BB:CC:DD:EE:FF) (Not required).
-  **POST_WAKE_CMD:** Command run at the end only if WAKE_CMD was executed (Not required).
-  **BASE_DIRS:** Array of relative directory paths under REMOTE_ROOT that must not be deleted when empty (Not required).
