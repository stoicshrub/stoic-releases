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
sudo pacman-key --lsign-key C56EDCF53C258036D4547AF044C4AF6294B2A12C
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
of them, or leave them all off to only install. The script keeps a copy
of your `pacman.conf` from before as `/etc/pacman.conf.before-stoic`.

Without `--repo`, the script installs one release instead: the latest,
or the version you give it (`stoic-releases/install-arch.sh 1.4.0`). It
checks the package against the release's checksums and installs it with
pacman. Stoic isn't updated after that until you run the script again.

### When the key changes

Stoic's signing key expires on 2028-12-10. It is renewed before then,
and it may one day be replaced; the release notes say when. Until you
take the new key, pacman refuses Stoic's updates (for a renewed key,
once the old date has passed). Run `git pull` in your clone, then:

```bash
stoic-releases/install-arch.sh --repo
```

By hand: download `stoic.asc` again and run the two `pacman-key` lines
above, with the fingerprint this README then shows.

### Fedora 44

Download the RPM from the
[releases page](https://github.com/stoicshrub/stoic-releases/releases) and install it:

```bash
sudo dnf install ./stoic-*.fc44.x86_64.rpm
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
