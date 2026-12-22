# Arcanix

> Arcanix is a hard fork of [Nixup](https://github.com/by-architect/Nixup) by neo. Installing Arcanix over Nixup
> takes over its data, module and app, and flakes written for Nixup (`nixupConfigurations`, `inputs.nixup`) still
> build.

Configure a rooted Android phone with Nix, as NixOS does: apps, app settings, system settings, services and
backups, all from one `configuration.nix`.

> **Warning:** this project is still in development. Back up everything first. I am not responsible for any
> data loss.

**[Read the documentation →](https://cramt.github.io/arcanix/docs.html)**

**ALL OPTIONS: https://github.com/cramt/arcanix/blob/main/templates/default/configuration.nix**

## Aim Of The Project

This project aims to close the gap between Android and Nix. You can install NixOS on a phone, but it does
not support every phone. Nix-on-Droid, on the other hand, does not have the permissions needed to manage
Android itself. What I found missing: a native app backup system driven by the config, installing apps pinned
by the config, stable background services and scripts, app settings, and more. Arcanix is built to cover all of
these, as close to how NixOS and nix-darwin do things as a phone allows.

## FEATURES
- Smart Backup: if new version of apk exist, it backups apk. Checks data changes of apps, if data changes, auto backups.
- Pinned app install: each app is an APK from Nix (a `fetchurl` with its hash, or a build), so a config always installs the same thing. With option, a build brings an app's data back from its backup.
- Backup Options: You can backup to remote device and restore from there. Imagine that, you don't have any data in your phone, just building nix system from github, and all your data comes from your server and being built. 
- Background services those run stable in background and start automaticly on boot: Tailscale, ssh, adb, caldav, ntfy, snapcast, snapclient and custom services like nixos does. Best way is that, option syntax is same with nixos. So one service file will run in both device. But careful about arm based packages. 
- Packages of nixos: Run nix-shell commands, install packages via config, use the terminal with your way just like nix-on-droid.
- App Settings: Change any app settings via config. No need to setup everything from stratch.
- Generations: Roll back, built on the phone or in pc. 

## What It Manages

- [Apps](https://cramt.github.io/arcanix/docs.html#nix-apks): each an APK that is a Nix package (a `fetchurl`
  of a release, a build of the app, or a file next to the config), pinned like the rest of the config
- [App settings](https://cramt.github.io/arcanix/docs.html#app-settings) and
  [system settings](https://cramt.github.io/arcanix/docs.html#system-settings)
- [Packages and a terminal](https://cramt.github.io/arcanix/docs.html#packages), users and
  [Home Manager](https://cramt.github.io/arcanix/docs.html#home-manager)
- [Services](https://cramt.github.io/arcanix/docs.html#services) and
  [NixOS's own service modules](https://cramt.github.io/arcanix/docs.html#nixos-modules)
- Apps' managed configuration, as an MDM sets it (`android.apps.<app>.managedConfig`), and Always-on VPN
- Magisk itself: Zygisk, the DenyList, and Magisk modules from zips in the store (`android.magisk`)
- Encrypted [backups](https://cramt.github.io/arcanix/docs.html#backups) of apps and folders
- Calendars, contacts and tasks from CalDAV/CardDAV servers, synced by Arcanix's app itself with DAVx⁵'s sync
- Notifications from [ntfy](https://ntfy.sh) topics, on ntfy.sh or a server of your own, with no ntfy app; and
  UnifiedPush for apps like Element, with Arcanix as their push distributor
- [Generations](https://cramt.github.io/arcanix/docs.html#building) you can roll back to, built on the
  phone or [from a PC](https://cramt.github.io/arcanix/docs.html#from-a-pc)

## Screenshots

<table>
  <tr>
    <td align="center"><img src="screenshots/build.png" width="180" alt="Build tab"><br>Build</td>
    <td align="center"><img src="screenshots/updates.png" width="180" alt="Updates tab"><br>Updates</td>
    <td align="center"><img src="screenshots/services.png" width="180" alt="Services tab"><br>Services</td>
    <td align="center"><img src="screenshots/logs.png" width="180" alt="Logs tab"><br>Logs</td>
    <td align="center"><img src="screenshots/terminal.png" width="180" alt="Terminal"><br>Terminal</td>
  </tr>
</table>

## Examples

Apps are APKs from Nix, pinned like everything else: the phone gets exactly that APK, and a new one in the config
is the update. Apps you install by hand are left alone (unless `android.strict` is on):

```nix
{ pkgs, ... }: {
  android.packages = [
    {
      id = "org.woheller69.level";
      apk = pkgs.fetchurl {
        url = "https://f-droid.org/repo/org.woheller69.level_35.apk";
        sha256 = "fbe2fa19b05adc4d1335f7a2456c138b8483b643746c45dee6c6fb14ca7a6db8";
      };
    }
    { id = "com.example.app"; apk = ./app.apk; }   # a file next to the config
  ];

  # Linux programs from nixpkgs, for the terminal and services
  environment.systemPackages = with pkgs; [ htop git vim rsync python3 ffmpeg ];
}
```

Services, with NixOS's own options:

```nix
{
  # Tailscale, run by root in userspace mode (no VPN slot; the Tailscale app can stay)
  services.tailscale = {
    enable = true;
    authKeyFile = ./tailscale.key;                    # logs in by itself
  };

  # Syncthing, set up from the config
  services.syncthing = {
    enable = true;
    settings.devices.laptop.id = "7CFNTQM-IMTJBHJ-3UWRDIU-ZGQJFR6-VCXZ3NB-XUH3KZO-N52ITXR-LAIYUAU";
    settings.folders.documents = {
      path = "/storage/emulated/0/Documents";
      devices = [ "laptop" ];
    };
  };

  # Calendars and contacts from a CalDAV/CardDAV server, synced by Arcanix's app itself (DAVx⁵'s sync)
  services.caldav = {
    enable = true;
    accounts.home = {
      url = "https://dav.example.org/";
      userName = "neo";
      passwordFile = ./dav-password;
    };
  };

  # Notifications from ntfy topics: send one from anywhere with curl -d "Backup done" ntfy.sh/phone-alerts-x7q2
  services.ntfy = {
    enable = true;
    topics = [ "phone-alerts-x7q2" "ntfy.example.org/backups" ];
  };

  # SSH: logins get root's shell with your Nix packages; 127.0.0.1 keeps it to the tailnet
  services.openssh = {
    enable = true;
    listenAddresses = [ { addr = "127.0.0.1"; port = 22; } ];
  };
  users.users.root.openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAA… you@laptop" ];
}
```

App and system settings:

```nix
{
  android.apps."org.thoughtcrime.securesms" = {
    permissions.camera = true;
    battery = "unrestricted";
  };
  networking.hostName = "phone";
  time.timeZone = "Europe/Istanbul";
  android.settings.display.darkMode = true;

  # What an MDM would set: the keys the app reads from its managed configuration
  android.apps."com.tailscale.ipn".managedConfig = { Hostname = "phone-vpn"; ForceEnabled = true; };
  android.settings.network.alwaysOnVpn = "com.tailscale.ipn";
}
```

Magisk, for passing Play Integrity on a rooted phone (Magisk loads it at the next start):

```nix
{ pkgs, ... }: {
  android.magisk = {
    zygisk = true;
    denylist = [ "com.google.android.gms" "com.android.vending" ];
    modules.playintegrityfix = pkgs.fetchurl {
      url = "https://github.com/osm0sis/PlayIntegrityFork/releases/download/v19/PlayIntegrityFork-v19.zip";
      hash = "sha256-g7TV8ydDgFxbWmk2HXO4q5wJUyXiTyBxGvoavqg3tY8=";
    };
  };
}
```

A service that drives an app waits for the phone's first unlock after a restart (Android keeps the apps out of reach
until then): `wantedBy = [ "android-unlocked.target" ];`.

More, with every option: [the documentation](https://cramt.github.io/arcanix/docs.html).

## Requirements

- A rooted phone: Magisk (tested), KernelSU or APatch.
- Android 11 or newer, 64-bit ARM (arm64).
- To set it up from a computer, as below: Linux or macOS with [Nix](https://nixos.org/download) (flakes on) and
  adb (`nix shell nixpkgs#android-tools` has it).

## Installation And Setup

1. Download `arcanix-v<version>.zip` from the [releases](https://github.com/cramt/arcanix/releases).
2. Magisk → Modules → Install from storage → pick the zip, then restart the phone.
3. Open **Arcanix**, and allow root and notifications.
4. Turn on USB debugging (Settings → Developer options), plug the phone into your computer, and allow the computer
   on the phone's screen.
5. On the computer, start `arcanix`, which takes you through the rest step by step:

   ```sh
   nix run github:cramt/arcanix#arcanix
   ```

   ![arcanix's menu: the phone, the config, and what to do](screenshots/arcanix.png)

6. **Make a config from a phone**: pick the phone (allow Shell when Magisk asks on its screen). arcanix reads its apps
   and settings into a config that keeps the phone as it is, then asks about the rest: updates, adb and SSH,
   Tailscale, backups, Nix packages and more (Enter skips a question). Nothing is written before you have seen it.
7. Build it, which arcanix offers next: **Dry run on the phone** shows what a build would change, changing nothing,
   and **Build it** makes the phone follow the config (after a dry run: **Build a config on a phone**, in the menu).

Later, **Change a config** in the same menu answers the questions again, and **Build a config on a phone** applies
the change. What each step does: [From A Computer: arcanix](#from-a-computer-arcanix).

Without a computer: press **New** in the app for a starter config, and follow
[Your first build](https://cramt.github.io/arcanix/docs.html#first-build).

## From A Computer: arcanix

`arcanix` takes you through it all from a computer, step by step, in a menu (arrow keys and Enter; each question says
what its option does, and Enter skips it):

```sh
nix run github:cramt/arcanix#arcanix
```

- **Make a config from a phone**: pick a phone adb sees (over USB, or the network); arcanix reads its apps and
  settings, then asks about what a phone cannot tell: Arcanix's update check on mobile data, a daily rebuild, adb
  over the network, this computer's adb and SSH keys, SSH, Tailscale, ntfy, CalDAV, Syncthing, backups, Nix packages
  (each looked up first: built for 64-bit ARM, and in cache.nixos.org), and a flake.nix too. A phone that runs a config of Arcanix's already is told about: one
  made from the phone has its apps and settings, not that config's services and secrets.
- **Change a config**: the same questions about a config you have: its file, of any name (configuration.nix, or a
  host's default.nix in a flake with other machines and shared modules), or its folder. Each shows what the config
  has now and where that is set, as a build reads it, through its flake. An answer changes that option where the file
  writes it, and nothing else; an option another module sets, a value the file works out (from secrets, say), or one
  the Arcanix its flake.lock pins has not got, is pointed out and left as it is. You see the change, checked in the
  flake's configuration with Arcanix's options, before anything is written.
- **Build a config on a phone**: the config is looked over first (its flake and which of its phones it makes,
  flake.lock, the files it names, git and its submodules), then built on the computer and applied on the phone
  (`arcanix-rebuild --flake '<flake>?submodules=1#<phone>'`), or copied to the phone and built there when its folder
  has all it needs (the files the phone's folder has besides are named before they are replaced); or the phone
  builds its own config, the one its app's Config picked. A dry run shows what would change.
- **Generations**: the phone's builds so far, each with the config it was built from (and the computer, for one
  built on a computer), and going back to one.

The phone's panel says which config its generation was built from, and which one the phone's own builds read (the
app's Build, and a daily rebuild): after a build on a computer they are not the same, and the question about the daily
rebuild says what it would build.

The same steps without questions, for scripts: `arcanix-config create` and `arcanix-rebuild switch`
(`nix run github:cramt/arcanix#<name> -- --help`).

## Issues

Open an [issue](https://github.com/cramt/arcanix/issues/new/choose) with one of the two forms, which start the
title with its kind:

| Title starts with   | For                                              |
|---------------------|--------------------------------------------------|
| `[BUG]`             | Something is broken or does not work as expected |
| `[FEATURE REQUEST]` | An idea or an improvement                        |

Please search the existing issues first; if yours is already there, add a thumbs
up reaction to it instead of opening a new one. Security problems should be reported privately, as a
[security advisory](https://github.com/cramt/arcanix/security/advisories/new).

## License

[GPL-3.0](LICENSE). Arcanix includes Termux's terminal code (Apache 2.0) and Nix-on-Droid's terminal options
(MIT), DAVx⁵'s synctools (GPL-3.0) and dav4jvm (MPL 2.0) for the calendar and contacts sync, and ships Nix
(LGPL 2.1); see [NOTICE](NOTICE).
