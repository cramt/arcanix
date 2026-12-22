# Looks for a newer Arcanix (its module's update.json, as the Magisk app does), or installs it.
# The config's apps update with the config (a new APK in android.packages), so a build updates them.
# Runs as root. Arguments: who started it (app, job, network, adb, action), then what to do:
#   check            looks for a newer Arcanix (and keeps what it found for the app)
#   auto             the same, as the phone's own check, every 6 hours (job: the app's) and once
#                    it joins a network (network: the engine's network watch). It runs on Wi-Fi (on
#                    mobile data too with android.updates.onlyOnUnmetered = false), with the battery
#                    not low, not within an hour of the last one
#   self             as check
#   self-install     installs the newer Arcanix, once it is checked (Arcanix's module, newer, its
#                    app signed with the installed app's key): from the next restart
MODDIR=${0%/*}
BY=${1:-manual}
MODE=${2:-check}
[ $# -ge 2 ] && shift 2
. "$MODDIR/common.sh"

case "$MODE" in
  check | self) run_open update "Arcanix's update check" ;;
  auto)
    # The phone's own check runs when the engine says so (update-due: on a network it may use, ...); else it only
    # says why, here and in $LOG.
    if [ "$BY" = job ] || [ "$BY" = network ]; then
      engine update-due
      [ $? = 2 ] && exit 0
    fi
    run_open update "Automatic update check" ;;
  self-install) run_open update "Arcanix's update"; event update start "Updating Arcanix"; engine self-update --install; exit $? ;;
  *) fail "update.sh: no such thing to do: $MODE (check, auto, self, self-install)" ;;
esac
# One that cannot be checked now (offline, no release yet) only says so.
engine self-update || log "Arcanix's own update could not be checked (see above)"
