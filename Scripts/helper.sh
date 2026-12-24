#!/bin/bash
# Install, uninstall, or inspect the optional MacPowerFlow root helper.
# Usage: helper.sh install /path/to/macharge-helper
#        helper.sh uninstall
#        helper.sh status
set -euo pipefail

LABEL="com.macharge.helper"
DAEMON="/Library/PrivilegedHelperTools/com.macharge.helper"
PLIST="/Library/LaunchDaemons/com.macharge.helper.plist"
LOG_DIR="/Library/Logs/Macharge"
LOG_FILE="$LOG_DIR/helper.log"
SOCKET="/var/run/macharge-helper.sock"
ACTION="${1:-status}"
HELPER_SRC="${2:-}"

if [[ "$ACTION" == "status" ]]; then
    echo "daemon: $DAEMON"
    echo "plist:  $PLIST"
    echo "socket: $SOCKET"
    [[ -x "$DAEMON" ]] && echo "binary: installed" || echo "binary: missing"
    [[ -S "$SOCKET" ]] && echo "socket: present" || echo "socket: absent"
    launchctl print "system/$LABEL" 2>/dev/null | sed -n '1,16p' || true
    exit 0
fi

if [[ "$(id -u)" -ne 0 ]]; then
    echo "helper.sh $ACTION must run as root" >&2
    exit 1
fi

case "$ACTION" in
    install)
        if [[ -z "$HELPER_SRC" || ! -f "$HELPER_SRC" ]]; then
            echo "helper binary not found: ${HELPER_SRC:-<empty>}" >&2
            exit 1
        fi
        /bin/mkdir -p /Library/PrivilegedHelperTools "$LOG_DIR"
        /bin/launchctl bootout "system/$LABEL" 2>/dev/null || true
        /bin/sleep 0.3
        /bin/rm -f "$SOCKET"
        /usr/bin/install -o root -g wheel -m 755 "$HELPER_SRC" "$DAEMON"
        /bin/cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$DAEMON</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$LOG_FILE</string>
    <key>StandardErrorPath</key>
    <string>$LOG_FILE</string>
</dict>
</plist>
PLIST
        /usr/sbin/chown root:wheel "$PLIST"
        /bin/chmod 644 "$PLIST"
        /bin/chmod 755 "$LOG_DIR"
        /usr/sbin/chown root:wheel "$LOG_DIR"
        /bin/launchctl enable "system/$LABEL" 2>/dev/null || true
        /bin/launchctl bootstrap system "$PLIST"
        /bin/launchctl kickstart -k "system/$LABEL" 2>/dev/null || true
        for _ in $(seq 1 40); do
            [[ -S "$SOCKET" ]] && break
            /bin/sleep 0.1
        done
        if [[ -S "$SOCKET" ]]; then
            echo "installed $LABEL; socket ready at $SOCKET"
        else
            echo "installed $LABEL, but socket did not appear." >&2
            /usr/bin/tail -n 20 "$LOG_FILE" 2>/dev/null || true
            exit 1
        fi
        ;;
    uninstall)
        /bin/launchctl bootout "system/$LABEL" 2>/dev/null || true
        /bin/sleep 0.3
        /bin/rm -f "$PLIST" "$DAEMON" "$SOCKET"
        if [[ -f /var/run/macharge-helper.sleep-owned ]]; then
            /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1 || true
            /bin/rm -f /var/run/macharge-helper.sleep-owned
        fi
        /bin/rm -rf "$LOG_DIR"
        echo "uninstalled $LABEL"
        ;;
    *)
        echo "usage: $0 install /path/to/helper | uninstall | status" >&2
        exit 2
        ;;
esac
