#!/bin/bash
# Installs Stoic on Arch Linux from stoicshrub/stoic-releases on GitHub:
# from its pacman repository, which keeps Stoic up to date with the rest
# of the system, or once from a release. Downloads with curl; nothing
# needs a GitHub account.
#
# --repo adds the repository to /etc/pacman.conf as a [stoic] section
# (the file as it was before the first change kept as
# /etc/pacman.conf.before-stoic, before later ones with the time added),
# imports its key (stoic.asc beside this script, else the repository's
# copy, either taken only if it is the one key named below, stoic_key)
# into pacman's keyring and signs it locally, removes Stoic's earlier keys
# from there (old_keys), then runs `pacman -Syu
# stoic`. Every `pacman -Syu` then updates Stoic too. Running it again
# puts the section's SigLevel and this Server back as they should be and
# leaves its other lines alone. Without --repo it downloads a
# release's package, checks it against the release's SHA256SUMS, which
# the same key must have signed (SHA256SUMS.sig), and installs it with
# pacman -U; it isn't updated after that.
#
# The options for defaults then make Stoic a default through
# set-default.sh, next to this script. Run it as yourself, not as root.
# STOIC_RELEASES_REPO names another GitHub repository to take releases
# from.
#
#   install-arch.sh --repo           from the repository
#   install-arch.sh                  the latest release, once
#   install-arch.sh 1.6.0            that release (tag v1.6.0)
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
#   install-arch.sh --unsigned 1.6.0
#       install a release even if it has no signature, which each of
#       Stoic's should have: its checksums, from the same place as the package, show damage,
#       not who made it. A wrong signature is refused even so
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
# Stoic's signing key, the only one this script takes (pacman-repo.sh
# --export-key writes it). Its public part comes from beside the script:
# this repository's packaging/pacman/, or the public one's top folder;
# else from the repository's own copy.
stoic_key=17665953E997DE51A1BCB69907430BB0268B4AE5
# The keys it had before, which --repo takes out of pacman's keyring:
# pacman trusts a key it holds for every repository.
old_keys=(
    55559944AD20D5ADE9CDB7E1A5DD7139A37A459C # until 1.5.0
    C56EDCF53C258036D4547AF044C4AF6294B2A12C # 1.5.0 only
)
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
        sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"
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
need gpg
$download_only || need pacman
if $use_repo; then need pacman-key; fi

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

# take_key REFUSAL: makes $work/gnupg a keyring of Stoic's key alone, from
# $key_file or else the repository's copy, touching no other keyring. Ends
# the script, saying REFUSAL, unless that is the one key stoic_key names.
take_key() {
    local shown fingerprints
    if [[ -z $stoic_key ]]; then
        echo "This copy of install-arch.sh knows no key to check signatures with (its" >&2
        echo "stoic_key line): update it (git pull) and run it again." >&2
        exit 1
    fi
    if [[ ! -f $key_file ]]; then
        # The repository's copy is taken only if it is the key above.
        key_file=$work/stoic.asc
        key_name="The repository's stoic.asc"
        if ! fetch "$server/stoic.asc" "$key_file"; then
            echo "Stoic's key is missing at $server/stoic.asc: $1." >&2
            exit 1
        fi
    fi
    mkdir -m 700 "$work/gnupg"
    shown=$(gpg --homedir "$work/gnupg" --batch --with-colons --show-keys -- "$key_file" 2>/dev/null) || true
    mapfile -t fingerprints < <(awk -F: '$1 == "pub" { primary = 1; next }
        primary && $1 == "fpr" { print $10; primary = 0 }' <<<"$shown")
    if ((${#fingerprints[@]} != 1)) || [[ ${fingerprints[0]} != "$stoic_key" ]]; then
        echo "$key_name isn't Stoic's key ($stoic_key alone): $1." >&2
        echo "If Stoic's key was renewed or replaced, update this copy (git pull) and run it again." >&2
        exit 1
    fi
    echo "== Stoic's key: $stoic_key"
    gpg --homedir "$work/gnupg" --batch --quiet --import -- "$key_file" 2>/dev/null
}

# signed_by_stoic SIG FILE: whether SIG is a good signature of FILE by
# Stoic's key, neither expired nor revoked. After take_key.
signed_by_stoic() {
    local status
    status=$(gpg --homedir "$work/gnupg" --batch --status-fd 1 --verify -- "$1" "$2" 2>/dev/null) || return 1
    grep -q '^\[GNUPG:\] GOODSIG ' <<<"$status" &&
        grep -q "^\[GNUPG:\] VALIDSIG .* $stoic_key\$" <<<"$status"
}

# download_release TAG VERSION: downloads the release's Arch package to
# $work/$package (which it sets), once its SHA256SUMS is known to be
# Stoic's and to name that version. Ends the script otherwise.
download_release() {
    local tag=$1 version=$2 pkgver=${2//-/_} listed
    if ! fetch "$releases/download/$tag/SHA256SUMS" "$work/SHA256SUMS"; then
        echo "There's no release $tag (or it has no SHA256SUMS)." >&2
        exit 1
    fi
    if fetch "$releases/download/$tag/SHA256SUMS.sig" "$work/SHA256SUMS.sig"; then
        take_key "not installing Stoic"
        if ! signed_by_stoic "$work/SHA256SUMS.sig" "$work/SHA256SUMS"; then
            echo "Release $tag's SHA256SUMS isn't signed by Stoic's key: not installing it." >&2
            echo "If Stoic's key was renewed or replaced, update this copy (git pull) and run it again." >&2
            exit 1
        fi
        echo "== signature OK"
    elif $unsigned; then
        echo "== release $tag isn't signed: only checking its package for damage"
    else
        echo "Release $tag has no signature (SHA256SUMS.sig), though it should: not installing it." >&2
        echo "--repo installs the latest one from Stoic's signed repository;" >&2
        echo "--unsigned installs this one anyway, checked for damage but not for who made it." >&2
        exit 1
    fi
    # The name holds the version (a hyphen in it an underscore, as
    # release.sh names it), so an older release, signed too, can't be
    # served as this one.
    listed=$(sed -n 's/^[0-9a-f]\{64\} [ *]\(stoic-[0-9][0-9A-Za-z._+-]*-'"$arch"'\.pkg\.tar\.[a-z]\{1,4\}\)$/\1/p' \
        "$work/SHA256SUMS")
    package=$(sed -n "/^stoic-${pkgver//./\\.}-[0-9.]*-$arch\.pkg/{p;q}" <<<"$listed")
    if [[ -z $listed ]]; then
        echo "Release $tag has no Arch package for $arch." >&2
        exit 1
    fi
    if [[ -z $package ]]; then
        echo "Release $tag's SHA256SUMS is another version's ($listed): not installing it." >&2
        exit 1
    fi

    echo "== Stoic $version: $package"
    if ! fetch "$releases/download/$tag/$package" "$work/$package"; then
        echo "Release $tag lists $package but doesn't have it." >&2
        exit 1
    fi
    (cd "$work" && grep " [*]\{0,1\}${package//./\\.}\$" SHA256SUMS | sha256sum -c --quiet -) || {
        echo "$package doesn't match the release's SHA256SUMS; not installing it." >&2
        exit 1
    }
    echo "== checksum OK"
}

# drop_old_keys: takes the keys Stoic no longer signs with out of pacman's
# keyring. One that can't be removed is said and left.
drop_old_keys() {
    local old
    for old in "${old_keys[@]}"; do
        as_root pacman-key --list-keys "$old" >/dev/null 2>&1 || continue
        if as_root pacman-key --delete "$old"; then
            echo "== removed Stoic's old key from pacman's keyring: $old"
        else
            echo "Couldn't remove Stoic's old key, which pacman still trusts. Try again with:" >&2
            echo "  sudo pacman-key --delete $old" >&2
        fi
    done
}

# stoic_conf FILE SECTION: FILE with SECTION's lines in its [stoic] section,
# straight under the header, or as a new section at the end. Only what
# this script sets makes way for them: SigLevel, Server lines for this
# address, and the comment --unsigned writes. Every other line stays as
# it is, line ends included. Says which other SigLevel it replaced.
stoic_conf() {
    LC_ALL=C SECTION=$2 awk '
        function trimmed(text) {
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", text)
            return text
        }
        function key(text) { return trimmed(substr(text, 1, index(text, "=") - 1)) }
        function value(text) { return trimmed(substr(text, index(text, "=") + 1)) }
        function put(from, i) {
            for (i = from; i <= count; i++) print section[i] eol
        }
        BEGIN {
            count = split(ENVIRON["SECTION"], section, "\n")
            for (i = 1; i <= count; i++) {
                if (key(section[i]) == "SigLevel") level = value(section[i])
                if (key(section[i]) == "Server") server = value(section[i])
            }
            ours["# Unsigned (install-arch.sh --unsigned): pacman installs whatever this"]
            ours["# address serves, unchecked."]
        }
        NR == 1 { eol = /\r$/ ? "\r" : "" }
        /^[[:space:]]*\[.*\][[:space:]]*$/ {
            inside = trimmed($0) == "[stoic]"
            print
            if (inside) put(2)
            done = done || inside
            blank = 0
            next
        }
        inside && trimmed($0) in ours { ours_at = NR; next }
        inside && key($0) == "Server" && value($0) == server { next }
        inside && key($0) == "SigLevel" {
            # Not said of the one --unsigned wrote, under its comment.
            if (value($0) != level && !(value($0) == "Never" && ours_at == NR - 1))
                print "== your SigLevel = " value($0) " in [stoic] is replaced by SigLevel = " level > "/dev/stderr"
            next
        }
        { print; blank = /^[[:space:]]*$/ }
        END {
            if (!done) {
                if (NR && !blank) print eol
                put(1)
            }
        }
    ' "$1"
}

# replace_conf NEW: puts NEW's contents in $conf, or in the file $conf
# links to, keeping a copy of what was there. Ends the script if it can't.
replace_conf() {
    local target new backup=$conf.before-stoic
    # The first copy is the file as it was before Stoic; later ones have
    # the time added, so none is lost.
    [[ -e $backup ]] && backup=$backup.$(date +%Y%m%d-%H%M%S)
    while [[ -e $backup ]]; do backup=$backup.1; done
    target=$(readlink -f -- "$conf")
    # Written beside it with its owner and mode, on disk, then moved
    # over it, so the file is always whole.
    new=$target.stoic-new
    if ! { as_root cp -p -- "$target" "$backup" &&
        as_root rm -f -- "$new" &&
        as_root cp -- "$1" "$new" &&
        as_root chown --reference="$target" -- "$new" &&
        as_root chmod --reference="$target" -- "$new" &&
        as_root sync -- "$new" &&
        as_root mv -f -- "$new" "$target"; }; then
        as_root rm -f -- "$new"
        echo "Couldn't write $conf; it is as it was." >&2
        exit 1
    fi
    echo "== $conf now has the [stoic] section (as it was before this: $backup)"
}

# check_database: ends the script unless the repository is there and its
# database is signed by Stoic's key, or by nobody where that is allowed;
# sets signed.
check_database() {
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

    if $signed; then
        $unsigned && echo "== the repository is signed: --unsigned isn't needed"
        take_key "not adding the repository"
        # Checked here too, so a database the key didn't sign is caught
        # before anything changes.
        if ! signed_by_stoic "$work/stoic.db.sig" "$work/stoic.db"; then
            echo "The repository's database at $server isn't signed by Stoic's key: not adding it." >&2
            exit 1
        fi
    fi
}

# check_conf: ends the script where $conf can't take a [stoic] section.
check_conf() {
    local repos listed headers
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
    if ((headers > 1)); then
        echo "$conf has $headers [stoic] sections, which pacman refuses: leave one and run this again." >&2
        exit 1
    fi
    if LC_ALL=C awk '
        /^[[:space:]]*\[.*\][[:space:]]*$/ { inside = /^[[:space:]]*\[stoic\][[:space:]]*$/ }
        inside && /^[[:space:]]*Include[[:space:]]*=/ { found = 1 }
        END { exit !found }
    ' "$conf"; then
        echo "The [stoic] section in $conf has an Include line. A SigLevel in that file would" >&2
        echo "count after Stoic's and could turn the signature check off: move the file's lines" >&2
        echo "into the section, or remove the Include line, and run this again." >&2
        exit 1
    fi
}

# add_repository: --repo. Nothing changes before both checks.
add_repository() {
    local section
    check_database
    check_conf
    if $signed; then
        as_root pacman-key --add "$key_file"
        as_root pacman-key --lsign-key "$stoic_key"
        drop_old_keys
        # pacman checks the list it saved before it fetches a new one, and
        # asks to import the old key that signed it.
        as_root rm -f -- "$(pacman-conf --config "$conf" DBPath)"/sync/stoic.db{,.sig}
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

    stoic_conf "$conf" "$section" >"$work/pacman.conf"
    # cmp (diffutils) isn't in Arch's base.
    if [[ $(sha256sum <"$work/pacman.conf") == "$(sha256sum <"$conf")" ]]; then
        echo "== $conf already has the [stoic] section"
    else
        replace_conf "$work/pacman.conf"
    fi

    [[ -n $installed ]] && echo "== installed now: $installed"
    # The whole system with it: Arch doesn't support partial upgrades.
    as_root pacman -Syu --needed stoic
    pacman -Q stoic
    echo "== pacman -Syu updates Stoic from now on"
}

installed=$(pacman -Q stoic 2>/dev/null || true)

if $use_repo; then
    add_repository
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
    download_release "$tag" "$version"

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
# Not exec: that would leave $work behind. Its status is this script's.
"$set_default" "${defaults[@]}"
