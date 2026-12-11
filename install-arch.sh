#!/bin/bash
# Installs Stoic on Arch Linux from stoicshrub/stoic-releases on GitHub:
# from its pacman repository, which keeps Stoic up to date with the rest
# of the system, or once from a release. Downloads with curl; nothing
# needs a GitHub account.
#
# --repo adds the repository to /etc/pacman.conf as a [stoic] section
# (the file as it was before the first change kept as
# /etc/pacman.conf.before-stoic),
# imports its key (stoic.asc beside this script, else the repository's
# copy, either taken only if it is the one key named below, stoic_key)
# into pacman's keyring and signs it locally, then runs `pacman -Syu
# stoic`. Every `pacman -Syu` then updates Stoic too. Running it again
# puts the section back as it should be. Without --repo it downloads a
# release's package, checks it against the release's SHA256SUMS and
# installs it with pacman -U; it isn't updated after that.
#
# The options for defaults then make Stoic a default through
# set-default.sh, next to this script. Run it as yourself, not as root.
# STOIC_RELEASES_REPO names another GitHub repository to take releases
# from.
#
#   install-arch.sh --repo           from the repository
#   install-arch.sh                  the latest release, once
#   install-arch.sh 1.4.0            that release (tag v1.4.0)
#   install-arch.sh --download-only  fetch and check the package, don't
#                                    install it
#   install-arch.sh --default        install, then make Stoic the default
#                                    file manager and the Open and Save
#                                    dialog
#   install-arch.sh --file-manager   install, then only the first
#   install-arch.sh --picker         install, then only the second
#   install-arch.sh --repo --unsigned
#       add the repository while it is unsigned, which pacman otherwise
#       refuses: pacman then installs whatever that GitHub address serves,
#       unchecked, as root
set -euo pipefail

repo=${STOIC_RELEASES_REPO:-stoicshrub/stoic-releases}
if [[ ! $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
    echo "STOIC_RELEASES_REPO=$repo isn't a GitHub repository, like stoicshrub/stoic-releases." >&2
    exit 2
fi
# STOIC_RELEASES is for testing: a stand-in for GitHub's releases, which
# may be served over plain HTTP.
releases=${STOIC_RELEASES:-https://github.com/$repo/releases}
proto='=https'
[[ -n ${STOIC_RELEASES:-} ]] && proto='=https,http'
server=$releases/download/pacman
here=$(dirname "$0")
# Stoic's signing key, the only one --repo takes (pacman-repo.sh
# --export-key writes it). Its public part comes from beside the script:
# this repository's packaging/pacman/, or the public one's top folder;
# else from the repository's own copy.
stoic_key=C56EDCF53C258036D4547AF044C4AF6294B2A12C
key_file=$here/pacman/stoic.asc
[[ -f $key_file ]] || key_file=$here/stoic.asc
key_name=$key_file
set_default=$here/set-default.sh
conf=/etc/pacman.conf
arch=$(uname -m)
download_only=false
use_repo=false
unsigned=false
defaults=()
# The first of them as typed, for messages.
asked=
version=

for arg in "$@"; do
    case $arg in
    --download-only) download_only=true ;;
    --repo) use_repo=true ;;
    --unsigned) unsigned=true ;;
    --picker | --file-manager)
        defaults+=("$arg")
        asked=${asked:-$arg}
        ;;
    --default)
        defaults+=(--file-manager --picker)
        asked=${asked:-$arg}
        ;;
    -h | --help)
        sed -n '2,36s/^# \{0,1\}//p' "$0"
        exit 0
        ;;
    -*)
        echo "unknown option: $arg" >&2
        exit 2
        ;;
    *) version=${arg#v} ;;
    esac
done

if $use_repo; then
    if $download_only; then
        echo "--repo installs Stoic, so it can't go with --download-only." >&2
        exit 2
    fi
    if [[ -n $version ]]; then
        echo "The repository has only the latest release: for $version, leave out --repo." >&2
        exit 2
    fi
elif $unsigned; then
    echo "--unsigned is for --repo." >&2
    exit 2
fi
if [[ -n $version && ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
    echo "$version isn't a version, like 1.1.0." >&2
    exit 2
fi
if ((${#defaults[@]})); then
    if $download_only; then
        echo "$asked installs Stoic, so it can't go with --download-only." >&2
        exit 2
    fi
    # Defaults are the user's: root's would change nothing.
    if [[ $EUID -eq 0 ]]; then
        echo "$asked sets defaults for the user who runs it: run it as yourself, not as root." >&2
        exit 2
    fi
    # Before downloading anything, rather than after installing.
    if [[ ! -x $set_default ]]; then
        echo "$set_default is missing: run this script from a copy of the repository." >&2
        exit 1
    fi
fi

need() {
    command -v "$1" >/dev/null || {
        echo "$1 is needed" >&2
        exit 1
    }
}
need curl
need sha256sum
$download_only || need pacman
if $use_repo; then
    need pacman-key
    need gpg
fi

as_root() {
    if [[ $EUID -eq 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# fetch URL FILE: 0 when downloaded, 1 when the server has no such file
# (404); anything else ends the script.
fetch() {
    local code
    code=$(curl -sSL --proto "$proto" --proto-redir "$proto" -o "$2" -w '%{http_code}' \
        -- "$1" 2>"$work/curl-error") || {
        cat -- "$work/curl-error" >&2
        echo "Couldn't download $1." >&2
        exit 1
    }
    case $code in
    200) return 0 ;;
    404)
        rm -f -- "$2"
        return 1
        ;;
    *)
        rm -f -- "$2"
        echo "Couldn't download $1: the server answered HTTP $code." >&2
        exit 1
        ;;
    esac
}

installed=$(pacman -Q stoic 2>/dev/null || true)

if $use_repo; then
    if ! fetch "$server/stoic.db" "$work/stoic.db"; then
        echo "There's no repository at $server yet." >&2
        exit 1
    fi
    signed=false
    fetch "$server/stoic.db.sig" "$work/stoic.db.sig" && signed=true
    if ! $signed && [[ -n $stoic_key ]]; then
        echo "The repository at $server isn't signed, though it should be" >&2
        echo "(by $stoic_key): not adding it." >&2
        exit 1
    fi
    if ! $signed && ! $unsigned; then
        echo "The repository at $server isn't signed, so pacman would refuse it." >&2
        echo "To add it anyway, pass --unsigned: pacman then installs whatever that" >&2
        echo "address serves, unchecked, as root." >&2
        exit 1
    fi
    if $signed && [[ -z $stoic_key ]]; then
        echo "The repository is signed, but this copy of install-arch.sh knows no key" >&2
        echo "to check it with (its stoic_key line): update it (git pull) and run it again." >&2
        exit 1
    fi

    if $signed; then
        $unsigned && echo "== the repository is signed: --unsigned isn't needed"
        if [[ ! -f $key_file ]]; then
            # The repository's copy is taken only if it is the key above.
            key_file=$work/stoic.asc
            key_name="The repository's stoic.asc"
            if ! fetch "$server/stoic.asc" "$key_file"; then
                echo "The repository is signed, but its key is missing at $server/stoic.asc." >&2
                exit 1
            fi
        fi
        # The key's fingerprint, read without touching any keyring.
        mkdir -m 700 "$work/gnupg"
        shown=$(gpg --homedir "$work/gnupg" --batch --with-colons --show-keys -- "$key_file" 2>/dev/null) || true
        mapfile -t fingerprints < <(awk -F: '$1 == "pub" { primary = 1; next }
            primary && $1 == "fpr" { print $10; primary = 0 }' <<<"$shown")
        if ((${#fingerprints[@]} != 1)) || [[ ${fingerprints[0]} != "$stoic_key" ]]; then
            echo "$key_name isn't Stoic's key ($stoic_key alone): not adding the repository." >&2
            echo "If Stoic's key was renewed or replaced, update this copy (git pull) and run it again." >&2
            exit 1
        fi
        echo "== Stoic's key: $stoic_key"
        # Checked here too, so a database the key didn't sign is caught
        # before anything changes.
        gpg --homedir "$work/gnupg" --batch --quiet --import -- "$key_file" 2>/dev/null
        status=$(gpg --homedir "$work/gnupg" --batch --status-fd 1 \
            --verify -- "$work/stoic.db.sig" "$work/stoic.db" 2>/dev/null) || true
        if ! grep -q "^\[GNUPG:\] VALIDSIG .* $stoic_key\$" <<<"$status"; then
            echo "The repository's database at $server isn't signed by Stoic's key: not adding it." >&2
            exit 1
        fi
    fi

    if [[ ! -r $conf ]]; then
        echo "$conf can't be read as you, which pacman's own tools expect; not changing it." >&2
        exit 1
    fi
    # pacman refuses a repository set up twice, and one set up in a file
    # pacman.conf includes is to be changed there.
    repos=$(pacman-conf --config "$conf" --repo-list 2>"$work/pacman-conf-error") || {
        cat -- "$work/pacman-conf-error" >&2
        echo "pacman-conf can't read $conf; fix it first." >&2
        exit 1
    }
    listed=$(grep -cx stoic <<<"$repos" || true)
    headers=$(grep -c '^[[:space:]]*\[stoic\][[:space:]]*$' "$conf" || true)
    if ((listed > headers)); then
        echo "A [stoic] section is in a file $conf includes:" >&2
        sed -n 's/^[[:space:]]*Include[[:space:]]*=[[:space:]]*//p' "$conf" | sort -u |
            while IFS= read -r pattern; do
                # shellcheck disable=SC2086 # The Include line's glob.
                grep -ls '^[[:space:]]*\[stoic\][[:space:]]*$' -- $pattern | sed 's/^/  /' >&2 || true
            done
        echo "Remove it there and run this again, or change it there yourself." >&2
        exit 1
    fi

    if $signed; then
        as_root pacman-key --add "$key_file"
        as_root pacman-key --lsign-key "$stoic_key"
        section="[stoic]
SigLevel = Required
Server = $server"
    else
        echo "== the repository is unsigned: pacman won't check what it installs from it"
        section="[stoic]
# Unsigned (install-arch.sh --unsigned): pacman installs whatever this
# address serves, unchecked.
SigLevel = Never
Server = $server"
    fi

    # The [stoic] section put in place of the old one, or added at the end.
    SECTION=$section awk '
        /^[[:space:]]*\[[^]]*\][[:space:]]*$/ {
            name = $0
            gsub(/[][[:space:]]/, "", name)
            if (name == "stoic") {
                if (!done) print ENVIRON["SECTION"]
                done = skip = 1
                next
            }
            if (skip) print ""
            skip = 0
        }
        skip { next }
        { print; blank = ($0 ~ /^[[:space:]]*$/) }
        END {
            if (!done) {
                if (NR && !blank) print ""
                print ENVIRON["SECTION"]
            }
        }
    ' "$conf" >"$work/pacman.conf"
    # cmp (diffutils) isn't in Arch's base.
    if [[ $(sha256sum <"$work/pacman.conf") == "$(sha256sum <"$conf")" ]]; then
        echo "== $conf already has the [stoic] section"
    else
        # The file as it was before Stoic: later changes are only to the
        # [stoic] section.
        if [[ ! -e $conf.before-stoic ]]; then
            as_root cp -p -- "$conf" "$conf.before-stoic"
        fi
        # Written beside it with its owner and mode, on disk, then moved
        # over it, so the file is always whole.
        new=$conf.stoic-new
        if ! { as_root cp -- "$work/pacman.conf" "$new" &&
            as_root chown --reference="$conf" -- "$new" &&
            as_root chmod --reference="$conf" -- "$new" &&
            as_root sync -- "$new" &&
            as_root mv -f -- "$new" "$conf"; }; then
            as_root rm -f -- "$new"
            echo "Couldn't write $conf; it is as it was." >&2
            exit 1
        fi
        echo "== $conf now has the [stoic] section (as it was before Stoic: $conf.before-stoic)"
    fi

    [[ -n $installed ]] && echo "== installed now: $installed"
    # The whole system with it: Arch doesn't support partial upgrades.
    as_root pacman -Syu --needed stoic
    pacman -Q stoic
    echo "== pacman -Syu updates Stoic from now on"
else
    if [[ -n $version ]]; then
        tag=v$version
    else
        # releases/latest redirects to the latest release's page.
        page=$(curl -fsSLI --proto "$proto" --proto-redir "$proto" -o /dev/null -w '%{url_effective}' -- "$releases/latest") || {
            echo "Couldn't find the latest release at $releases." >&2
            exit 1
        }
        tag=${page##*/tag/}
        if [[ $tag == "$page" || ! $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
            echo "Couldn't find the latest release at $releases (got $page)." >&2
            exit 1
        fi
        version=${tag#v}
    fi
    if ! fetch "$releases/download/$tag/SHA256SUMS" "$work/SHA256SUMS"; then
        echo "There's no release $tag (or it has no SHA256SUMS)." >&2
        exit 1
    fi
    package=$(sed -n 's/^[0-9a-f]\{64\} [ *]\(stoic-[0-9][0-9A-Za-z._+-]*-'"$arch"'\.pkg\.tar\.[a-z]\{1,4\}\)$/\1/p' \
        "$work/SHA256SUMS" | head -n 1)
    if [[ -z $package ]]; then
        echo "Release $tag has no Arch package for $arch." >&2
        exit 1
    fi

    echo "== Stoic $version: $package"
    if ! fetch "$releases/download/$tag/$package" "$work/$package"; then
        echo "Release $tag lists $package but doesn't have it." >&2
        exit 1
    fi
    (cd "$work" && grep -E " [*]?${package//./\\.}\$" SHA256SUMS | sha256sum -c --quiet -) || {
        echo "$package doesn't match the release's SHA256SUMS; not installing it." >&2
        exit 1
    }
    echo "== checksum OK"

    if $download_only; then
        cp -- "$work/$package" .
        echo "== saved ./$package"
        exit 0
    fi

    [[ -n $installed ]] && echo "== installed now: $installed"
    as_root pacman -U --needed -- "$work/$package"
    pacman -Q stoic
fi

((${#defaults[@]})) || exit 0
exec "$set_default" "${defaults[@]}"
