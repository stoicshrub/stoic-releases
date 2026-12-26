# Stoic

A file manager for Wayland that works like Windows Explorer. Written in
Rust and plain GTK 4.

![Stoic's Details view](screenshot.png)

This repository holds Stoic's releases: packages for Arch Linux and
Fedora, and a pacman repository.

## Install

### Arch Linux

Stoic has its own pacman repository, so `pacman -Syu` keeps it up to
date with the rest of your system. Its packages are signed. First import
the key and sign it locally:

```bash
curl -fsSLO https://raw.githubusercontent.com/stoicshrub/stoic-releases/main/stoic.asc
sudo pacman-key --add stoic.asc
sudo pacman-key --lsign-key 17665953E997DE51A1BCB69907430BB0268B4AE5
```

Then add the repository at the end of `/etc/pacman.conf`:

```ini
[stoic]
SigLevel = Required
Server = https://github.com/stoicshrub/stoic-releases/releases/download/pacman
```

And install Stoic:

```bash
sudo pacman -Syu stoic
```

`install-arch.sh` does all of that for you, and with `--default` it
also makes Stoic your default file manager and your Open and Save
dialog:

```bash
git clone https://github.com/stoicshrub/stoic-releases
stoic-releases/install-arch.sh --repo --default
```

Use `--file-manager` or `--picker` instead of `--default` for just one
of them, or leave them all off to only install. In a `[stoic]` section
you already have, the script sets `SigLevel` and its own `Server` line
and leaves your other lines alone. It keeps a copy of your `pacman.conf`
before each change: the first as `/etc/pacman.conf.before-stoic`, later
ones with the time added.

Without `--repo`, the script installs one release instead: the latest,
or the version you give it (`stoic-releases/install-arch.sh 1.6.0`). It
checks that the release's checksums are signed with Stoic's key, checks
the package against them and installs it with pacman. Stoic isn't updated
after that until you run the script again.

Releases up to 1.5.0 have no such signature, so the script refuses them
unless you add `--unsigned`. It then only checks that the package isn't
damaged, not who made it. A wrong signature is always refused.

### When the key changes

Stoic's signing key expires on 2028-12-25. It is renewed before then,
and it may one day be replaced, as it was with 1.5.0 and again with 1.6.0;
the release notes say when. If pacman doesn't have the new key yet (or, for a renewed
one, once the old date has passed), `pacman -Syu` stops with a signature
error for `stoic` and updates nothing at all, not only Stoic. Run
`git pull` in your clone, then:

```bash
stoic-releases/install-arch.sh --repo
```

That takes the new key, removes Stoic's old ones from pacman's keyring and
updates the system.

By hand: download `stoic.asc` again, run the two `pacman-key` lines above
with the fingerprint this README then shows, and remove the old keys, which
pacman would otherwise go on trusting for every repository (it says so if
you never had one of them):

```bash
sudo pacman-key --delete 55559944AD20D5ADE9CDB7E1A5DD7139A37A459C
sudo pacman-key --delete C56EDCF53C258036D4547AF044C4AF6294B2A12C
```

To update the rest of the system first, without Stoic: put a `#` before
each line of the `[stoic]` section in `/etc/pacman.conf`, run
`sudo pacman -Syu`, and take the `#`s out again. Only then run the script
or import the key by hand. Run while the section is commented out, the
script adds a second one, and with both pacman refuses to run at all.
Stoic stays installed meanwhile. `--ignore stoic` doesn't help: it skips
the package, but pacman refuses the repository's database before it gets
that far. (This is worked out from pacman's manual, not tried.)

### Fedora 45

Download the RPM from the
[releases page](https://github.com/stoicshrub/stoic-releases/releases) and install it:

```bash
sudo dnf install ./stoic-*.fc45.x86_64.rpm
```

### Other distributions

`stoic-VERSION-x86_64-linux.tar.gz` on the releases page holds the same
files in their install layout (`usr/bin`, `usr/share`). Stoic needs GTK
4.12 or newer and libarchive.

### Making it the default

`set-default.sh` makes an installed Stoic your default file manager and
your Open and Save dialog, on any distribution. `--file-manager` or
`--picker` sets just one of them. Run it as yourself, not as root:

```bash
git clone https://github.com/stoicshrub/stoic-releases
stoic-releases/set-default.sh
```

If your `~/.config/mimeapps.list` is a link, as with some dotfile
managers, the script leaves it alone, shows the lines to add to it
yourself, does the rest and ends with exit status 1.

bubblewrap, tumbler, GVfs and ffmpeg are optional but recommended
(sandboxed thumbnails and 7-Zip, the Trash, drives and remote folders, a
video's dimensions and duration in Properties).

## Open and Save dialogs

Apps that use the desktop's file chooser portal, such as Firefox,
Chromium, Flatpak apps and most GTK 4 apps, can show Stoic instead of
the usual GTK dialog. This needs xdg-desktop-portal 1.21.1 or newer.

Besides the scripts, you can turn it on and off in Settings → General,
or with `stoic --open-save-dialogs=on` (`=off`, `=status`). GTK's
dialog stays as the fallback.

The portal only reads its config when it starts, so it has to be
restarted after a change. The scripts and the Settings switch offer to
do that, which closes any open dialogs and ends screen sharing. Apps
that were already running keep their old dialog until you restart them
as well.

## Settings

Open them from the menu or with Ctrl+Comma. They're stored in
`~/.config/stoic/config.toml`, which you can also edit while Stoic is
running.

## About this repository

Stoic is a personal project. This repository only publishes its
releases. Issues and pull requests are closed, and contributions aren't
accepted.

## License

0BSD. See [LICENSE](LICENSE).
