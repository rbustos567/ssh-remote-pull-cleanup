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
├── device_backup.conf.example   # Example device configuration profile
└── README.md
