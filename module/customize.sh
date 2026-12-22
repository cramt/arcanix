# Runs once while Magisk installs the module (sourced by Magisk's installer): makes
# Nix runnable, installs the app, and starts the phone off with the default profile
# (which manages nothing). The config is the user's, wherever they keep it: the app's
# Config picks it, and Arcanix makes no folder for it.
[ "$API" -ge 30 ] || abort "! Needs Android 11 or newer (this phone has API $API)."
[ "$ARCH" = arm64 ] || abort "! Needs a 64-bit ARM phone (this one is $ARCH): Nix is built for it."
# What it makes is root's to write (Magisk's own umask is 0; see common.sh).
umask 022

# Arcanix is a fork of Nixup (once Seraph, and Andronix before that). An install of either is taken over,
# so what it kept goes on: the values to give back (original/), the apps it installed,
# the generations, the indexes, the secrets and the homes. Its module goes without its
# uninstall script running (that would give every setting back and remove its apps:
# Arcanix keeps managing them), and so does its app. Before common.sh, which makes Arcanix's
# own data folder.
if [ -d /data/adb/nixup ] && [ ! -L /data/adb/nixup ] && [ ! -e /data/adb/arcanix ]; then
  # A link is left where it was: configs name files in it (secrets: /data/adb/nixup/secrets/...),
  # and the services still running from it go on until the restart.
  mv /data/adb/nixup /data/adb/arcanix && ln -s arcanix /data/adb/nixup && ui_print "- Took over Nixup's data"
fi
if [ -d /data/adb/andronix ] && [ ! -e /data/adb/arcanix ]; then
  mv /data/adb/andronix /data/adb/arcanix && ui_print "- Took over Andronix's data"
fi
# Nixup's config stays where it is (the app's Config picked it, and Arcanix reads it from there);
# Andronix's was in a folder of its own, which becomes Arcanix's.
if [ -d /sdcard/Andronix ] && [ ! -e /sdcard/Arcanix ]; then
  mv /sdcard/Andronix /sdcard/Arcanix
  for name in phone.nix phone.nix.old; do
    [ -f "/sdcard/Arcanix/$name" ] && mv "/sdcard/Arcanix/$name" "/sdcard/Arcanix/configuration${name#phone}"
  done
  ui_print "- Took over the config: /sdcard/Arcanix/configuration.nix"
fi
for old in nixup andronix; do
  for dir in /data/adb/modules/$old /data/adb/modules_update/$old; do
    [ -d "$dir" ] && rm -rf "$dir" && ui_print "- Removed the old module ($dir)"
  done
  rm -f /data/adb/service.d/$old-restore.sh
done
pm uninstall dev.nixup.manager < /dev/null > /dev/null 2>&1 \
  && ui_print "- Removed the Nixup app: allow the Arcanix app root when it asks"
pm uninstall dev.andronix.manager < /dev/null > /dev/null 2>&1 && ui_print "- Removed the Andronix app"

set_perm "$MODPATH/bin/nix" 0 0 0755
# What tells the app about events, for the services too ($ARCANIX_NOTIFY).
set_perm "$MODPATH/notify.sh" 0 0 0755
# arcanix-shell, arcanix-rebuild, arcanix-backup, arcanix-version (and nixos-version, its NixOS name), in /system/bin once
# Magisk mounts the module (from the next start).
for name in arcanix-shell arcanix-rebuild arcanix-backup arcanix-version nixos-version; do
  set_perm "$MODPATH/system/bin/$name" 0 0 0755
done
# Nix's other commands are nix itself by another name (it acts as the one it is run by): the module's scripts run
# nix-instantiate and nix-store, and nix-channel finds nix-env next to it (the shells' are in /etc/arcanix/bin).
for name in nix-build nix-channel nix-collect-garbage nix-copy-closure nix-daemon nix-env nix-hash nix-instantiate \
  nix-prefetch-url nix-shell nix-store; do
  ln -sf nix "$MODPATH/bin/$name"
done

# Streamed in, so the installer does not need to read the module's folder.
ui_print "- Installing the app"
# For the phone's owner only: Magisk gives root to the owner's apps (its default), and an app clone,
# work profile or other user would only be refused it, without asking.
install_app() { pm install -r --user 0 -S "$(stat -c %s "$MODPATH/app.apk")" < "$MODPATH/app.apk" 2>&1; }
said=$(install_app)
case "$said" in
  *Success*) ;;
  *INSTALL_FAILED_UPDATE_INCOMPATIBLE* | *INSTALL_FAILED_VERSION_DOWNGRADE* | *"signatures do not match"*)
    # The app there is signed with another key (a build of one's own, or a release after one), or
    # is newer: it goes first. It keeps little of its own (Arcanix's data is in /data/adb/arcanix): its
    # calendar and contacts accounts go with it (the server keeps them, and the next build adds
    # them again); the root solution asks once more to let it use root, as for any app installed anew.
    ui_print "- The app there is signed with another key, or is newer: replacing it"
    ui_print "  (its calendar and contacts accounts, services.caldav's, go with it: the next build adds them again)"
    pm uninstall dev.arcanix.manager < /dev/null > /dev/null 2>&1
    said=$(install_app)
    ui_print "- Arcanix's app is a new app to the root solution now: allow it root again when it asks" ;;
esac
case "$said" in
  *Success*) ;;
  *) ui_print "! The app did not install ($said): install app.apk from the module's folder by hand." ;;
esac
# Out of the phone's other users (an app clone's, a work profile's), where an earlier install put it.
for user in $(pm list users 2> /dev/null | sed -n 's/.*UserInfo{\([0-9]*\):.*/\1/p'); do
  [ "$user" = 0 ] && continue
  pm list packages --user "$user" dev.arcanix.manager 2> /dev/null | grep -qx 'package:dev.arcanix.manager' || continue
  pm uninstall --user "$user" dev.arcanix.manager < /dev/null > /dev/null 2>&1 \
    && ui_print "- Removed the app from user $user (an app clone or work profile): root is the owner's"
done
# Its notifications say how installs and updates go.
pm grant dev.arcanix.manager android.permission.POST_NOTIFICATIONS > /dev/null 2>&1

# A profile built on the phone stays; only the first time does the default one go in.
MODDIR=$MODPATH
BY=install
. "$MODPATH/common.sh"
[ -f "$PROFILE" ] || cp -f "$MODPATH/profile.json" "$PROFILE"
source=$(config_source)
if [ -n "$source" ]; then
  ui_print "- Config: $source (the app's Build applies it)"
else
  ui_print "- No config yet: in the Arcanix app, Config picks your configuration.nix or flake.nix (New makes one)"
fi
# The app schedules its update check (a new app has none yet).
tell_app schedule
