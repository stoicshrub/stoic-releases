#!/bin/bash
# Makes an installed Stoic your default file manager, your Open and Save
# dialog, or both, on any distribution. install-arch.sh runs it after
# installing; run it yourself after installing another way. Run it as
# yourself, not as root: both settings are per user.
#
#   packaging/set-default.sh                 both
#   packaging/set-default.sh --file-manager  folders open in Stoic, and
#                                            other apps' Show in Folder
#   packaging/set-default.sh --picker        Open and Save dialogs
#
# The file manager: xdg-mime's default for folders, and a user D-Bus
# service so Show in Folder starts Stoic when it isn't running. Where
# mimeapps.list is a link it is left alone: the script says what to put in
# it by hand, does the rest and ends with exit status 1. The picker:
# `stoic --open-save-dialogs=on`, then an offer to restart
# xdg-desktop-portal, which reads its configuration only when it starts.
set -euo pipefail

# The installed stoic, not one earlier in PATH. STOIC is for testing.
stoic=${STOIC:-/usr/bin/stoic}
desktop_file=io.github.stoicshrub.Stoic.desktop
file_manager=false
picker=false

for arg in "$@"; do
    case $arg in
    --file-manager) file_manager=true ;;
    --picker) picker=true ;;
    -h | --help)
        sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"
        exit 0
        ;;
    *)
        echo "unknown option: $arg" >&2
        exit 2
        ;;
    esac
done
if ! $file_manager && ! $picker; then
    file_manager=true
    picker=true
fi

if [[ $EUID -eq 0 ]]; then
    echo "Run this as yourself, not as root: defaults are per user." >&2
    exit 2
fi
if [[ ! -x $stoic ]]; then
    echo "Stoic isn't installed ($stoic is missing). Install it first." >&2
    exit 1
fi

# What this script ends with: 1 once something was left for the user.
status=0

# Makes Stoic the default for folders, or says why not.
folders_open_in_stoic() {
    local before list=${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list
    before=$(xdg-mime query default inode/directory 2>/dev/null || true)
    if [[ $before == "$desktop_file" ]]; then
        echo "Folders already open in Stoic."
    elif [[ -L $list ]]; then
        # On KDE xdg-mime puts a file in the link's place. Stoic's own
        # Set as Default refuses where GLib would (src/apps.rs,
        # write_refusal).
        echo "$list is a link, which xdg-mime may replace with a file, so it is left as it is." >&2
        echo "To open folders in Stoic, have these lines in the file it leads to:" >&2
        echo "  [Default Applications]" >&2
        echo "  inode/directory=$desktop_file" >&2
        status=1
    else
        # xdg-mime can't make the folder its file goes in, and says it
        # worked anyway: check what it says afterwards.
        mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}"
        xdg-mime default "$desktop_file" inode/directory || true
        if [[ $(xdg-mime query default inode/directory 2>/dev/null) != "$desktop_file" ]]; then
            echo "xdg-mime couldn't make Stoic the default for folders." >&2
            exit 1
        fi
        echo "Folders now open in Stoic (before: ${before:-nothing set})."
    fi
}

if $file_manager; then
    echo "== Default file manager"
    command -v xdg-mime >/dev/null || {
        echo "xdg-mime is needed (the xdg-utils package)." >&2
        exit 1
    }
    folders_open_in_stoic

    # Show in Folder asks whoever owns org.freedesktop.FileManager1. A
    # user service file of that name wins over other file managers'
    # system ones. Stoic's is named after Stoic, so it's copied under the
    # bus name: dbus-broker warns about a user file named otherwise.
    services=${XDG_DATA_HOME:-$HOME/.local/share}/dbus-1/services
    ours=$(dirname "$stoic")/../share/dbus-1/services/io.github.stoicshrub.Stoic.FileManager1.service
    target=$services/org.freedesktop.FileManager1.service
    # Whether a service file starts Stoic: an older copy of Stoic's own,
    # which is simply replaced.
    starts_stoic() {
        local command
        command=$(sed -n 's/^Exec=\([^ ]*\).*/\1/p' "$1" | head -n 1)
        [[ ${command##*/} == stoic ]]
    }
    # cmp (diffutils) isn't in Arch's base.
    if [[ ! -f $ours ]]; then
        echo "Stoic's FileManager1 service file is missing ($ours); skipping Show in Folder." >&2
    elif [[ -f $target && $(sha256sum <"$ours") == "$(sha256sum <"$target")" ]]; then
        echo "Show in Folder already opens Stoic."
    else
        mkdir -p "$services"
        # Another program's file is kept: the first as .before-stoic, any
        # later one beside it with the time, so none is lost.
        if [[ -e $target ]] && ! starts_stoic "$target"; then
            kept=$target.before-stoic
            [[ -e $kept ]] && kept=$kept.$(date +%Y%m%d-%H%M%S)
            mv -- "$target" "$kept"
            echo "Kept the old $target as $kept."
        fi
        cp -- "$ours" "$target"
        # dbus-daemon notices new service files itself; dbus-broker only
        # on a reload. Neither is needed for the next login.
        dbus-send --session --type=method_call --dest=org.freedesktop.DBus \
            /org/freedesktop/DBus org.freedesktop.DBus.ReloadConfig >/dev/null 2>&1 || true
        echo "Show in Folder now opens Stoic. A file manager that's running keeps it until it quits."
    fi
    if ((status)); then
        echo "To undo: delete $target."
    else
        echo "To undo: xdg-mime default <your old file manager>.desktop inode/directory, and delete $target."
    fi
fi

# Turns Stoic's Open and Save dialogs on and offers the portal's restart.
# Where nothing is left to do it ends the script, with status.
open_save_dialogs() {
    echo "== Open and Save dialogs"
    manager=false
    if command -v systemctl >/dev/null && session=$(systemctl --user show-environment 2>/dev/null); then
        manager=true
        # The portal reads the file for the desktop it was started with; from
        # ssh or a text console this shell's may be another (or none).
        theirs=$(sed -n 's/^XDG_CURRENT_DESKTOP=//p' <<<"$session")
        if [[ ${XDG_CURRENT_DESKTOP:-} != "$theirs" ]]; then
            echo "Warning: this shell's XDG_CURRENT_DESKTOP (${XDG_CURRENT_DESKTOP:-unset}) isn't xdg-desktop-portal's (${theirs:-unset})," >&2
            echo "so the portal may read another file than the one below. Run this from a terminal in your" >&2
            echo "desktop session, or check there with: stoic --open-save-dialogs=status" >&2
        fi
    fi
    # It prints what it changed, or why it can't (exit status 1).
    said=$("$stoic" --open-save-dialogs=on) || exit 1
    echo "$said"
    # Already on: nothing to restart. This depends on stoic's wording
    # (portal_config::command: "SWITCH is now on: …").
    grep -q '^Use Stoic for Open and Save Dialogs is now on' <<<"$said" || exit $status
    # Without a systemd user manager, logging out and in (as it said) is all.
    $manager || exit $status
    answer=
    read -r -p "Restart xdg-desktop-portal now? Open and Save dialogs apps have open will close and screen sharing ends. [y/N] " answer || true
    if [[ $answer == [yY]* ]]; then
        # Only a running portal, as the Settings switch does: one that isn't
        # starts with the change.
        if systemctl --user try-restart xdg-desktop-portal.service; then
            echo "== apps you start from now on use Stoic's Open and Save dialogs (restart any already open)"
        else
            echo "xdg-desktop-portal couldn't be restarted. Apps use Stoic's dialogs after you log out and back in." >&2
        fi
    fi
}

if $picker; then open_save_dialogs; fi
exit $status
