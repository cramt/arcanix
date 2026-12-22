package dev.arcanix.manager.engine

import org.json.JSONObject
import java.io.File

/**
 * The phone's own update check (update.sh auto), which looks for a newer Arcanix (see SelfUpdate). It comes every 6
 * hours (the app's job) and as soon as the phone joins a network it may use (the network watch: [watch], [joined]),
 * and runs when [due] says so: on such a network (Wi-Fi only, unless android.updates.onlyOnUnmetered is false), with
 * the battery not low, and not within an hour of the last one. So a check that came while the phone was offline, or on
 * mobile data, runs once it is back, not at the next 6 hours. The config is the last build's profile.
 */
class Updates(private val data: File, private val profile: File = File(data, "profile.json")) {
    /** When the phone's own check last ran (epoch seconds), which [due] keeps. */
    private val autoFile = File(data, "update-auto")

    /** Whether the phone was on a network the check may use at the network watch's last look, with the boot it was in. */
    private val networkFile = File(data, "update-network")

    private val android: JSONObject? by lazy { if (profile.isFile) JSONObject(profile.readText()).optJSONObject("android") else null }

    /** Whether the config keeps the phone's own check to unmetered networks (Wi-Fi): android.updates.onlyOnUnmetered. */
    private val onlyOnUnmetered: Boolean get() = android?.optJSONObject("updates")?.optBoolean("onlyOnUnmetered", true) ?: true

    /** Whether the phone's own check may use the networks the phone is [online] by. */
    private fun usable(online: Device.Online?) = online == Device.Online.UNMETERED || (online == Device.Online.METERED && !onlyOnUnmetered)

    /**
     * Whether the phone's own check runs now, which update.sh asks first: once the phone was unlocked since it started
     * (the apps' data is out of reach until then, as resume.sh waits for it), on a network it may use, with the battery
     * not low, and not within an hour of the last one (from now on, this one). 0 when it runs, else [WAITS], having said
     * why. Where the network cannot be told here, it runs on any, as it did before it looked.
     */
    fun due(): Int {
        val online = Device.online()
        val now = System.currentTimeMillis() / 1000
        val last = runCatching { autoFile.readText().trim().toLong() }.getOrNull()
        val why = when {
            !Device.unlocked() -> "the phone was not unlocked since it started; it checks once it is"
            online == Device.Online.OFFLINE -> "the phone is offline; it checks once the phone is online"
            online != null && !usable(online) ->
                "the phone is on metered networks only (mobile data), and android.updates.onlyOnUnmetered keeps it to Wi-Fi; it checks once the phone joins one"
            !Device.charging() && (Device.batteryLevel() ?: 100) < LOW_BATTERY -> "the battery is low"
            last != null && now - last in 0 until GAP -> "the last one was ${(now - last) / 60} minutes ago (one an hour at most)"
            else -> null
        }
        if (why != null) {
            Out.line("The automatic update check waits: $why")
            return WAITS
        }
        if (online == null) Out.line("(The phone's network cannot be told here: the automatic update check runs on any)")
        autoFile.writeText("$now\n")
        return 0
    }

    /**
     * The network watch's look (see [watch]), after the phone's networks changed: when the phone has just joined a
     * network the check may use, the phone's own check starts at once (update.sh network auto), which [due] lets run
     * unless one ran in the last hour.
     */
    fun joined(): Int {
        if (!profile.isFile || !justJoined()) return 0
        val module = Notify.module ?: throw Stop("the module's folder is not known (the engine runs from it), so the update check cannot start", 1)
        val launcher = runCatching { listOf(Units.busybox(), "setsid") }.getOrDefault(listOf("/system/bin/setsid"))
        return runCatching {
            ProcessBuilder(launcher + listOf("sh", File(module, "update.sh").path, "network", "auto"))
                .directory(module).redirectInput(File("/dev/null")).redirectOutput(File("/dev/null")).redirectError(File("/dev/null"))
                .apply { listOf("ARCANIX_RUN", "ARCANIX_KIND", "ARCANIX_QUIET", "ARCANIX_SOURCE", "ARCANIX_PROFILE").forEach { environment().remove(it) } }
                .start()
            Out.line("The phone joined a network the update check may use: it checks now")
            0
        }.getOrElse { throw Stop("the update check could not start: ${it.message}", 1) }
    }

    /**
     * Whether the phone has just joined a network the check may use: it is on one now, and was on none at the last look
     * of this boot (a boot starts on none, and until the phone's first unlock it counts as on none: see [due]). What it
     * is on now is kept for the next look.
     */
    private fun justJoined(): Boolean {
        val boot = runCatching { File("/proc/sys/kernel/random/boot_id").readText().trim() }.getOrDefault("")
        val now = Device.unlocked() && usable(Device.online())
        val before = runCatching { networkFile.readText().trim().split(' ') }.getOrNull()
            ?.takeIf { it.size == 2 && it[0] == boot }?.get(1) == "1"
        networkFile.writeText("$boot ${if (now) 1 else 0}\n")
        return now && !before
    }

    companion object {
        /** [due]'s status when the check does not run now: as the engine's "stopped before changing anything". */
        const val WAITS = 2

        /** The phone's own check runs once an hour at most (seconds): a network that comes and goes does not check each time. */
        private const val GAP = 3600L

        /** As Android's jobs (and system.autoUpgrade's timer) take a low battery, in percent. */
        private const val LOW_BATTERY = 15

        private const val WATCH_MARK = "arcanix-update-watch"

        /**
         * Starts the update check's network watch, unless it runs, once there is a build ([profile]; before, there is
         * nothing to update): a loop of its own ([WATCH]) that looks at the phone's networks every 20 seconds, and when
         * they change has the engine see whether the phone has just joined a network the check may use ([joined]), which
         * then checks at once. Started by each build and at [boot]: one started by a build counts the network the phone
         * is on now as one it was on already, and one at boot does not (the phone just started, on none).
         */
        fun watch(data: File, profile: File = File(data, "profile.json"), boot: Boolean = false) {
            val module = Notify.module ?: return
            val pidFile = File(data, "update-watch.pid")
            if (!profile.isFile || watching(pidFile) != null) return
            if (!boot) runCatching { Updates(data, profile).justJoined() }
            runCatching {
                val busybox = Units.busybox()
                val background = File(data, "units/background.sh")
                val command = listOf(busybox, "setsid", "sh", "-c", WATCH, WATCH_MARK, File(module, "app.apk").path, pidFile.path)
                // Below the apps on the screen, as the timers' loops are (see Units' BACKGROUND), with what it starts.
                ProcessBuilder(if (background.isFile) listOf(busybox, "sh", background.path, busybox, "19") + command else command)
                    .redirectInput(File("/dev/null")).redirectOutput(File("/dev/null")).redirectError(File("/dev/null"))
                    .apply { listOf("ARCANIX_RUN", "ARCANIX_KIND", "ARCANIX_QUIET").forEach { environment().remove(it) } }.start()
            }
        }

        /** Stops the network watch: the module is being removed. */
        fun unwatch(data: File) {
            val pidFile = File(data, "update-watch.pid")
            watching(pidFile)?.let { Device.run("kill", "-TERM", "$it") }
            pidFile.delete()
        }

        /** The network watch's loop, while it runs. */
        private fun watching(pidFile: File): Int? = runCatching { pidFile.readText().trim().toInt() }.getOrNull()
            ?.takeIf { pid -> runCatching { File("/proc/$pid/cmdline").readText() }.getOrDefault("").contains(WATCH_MARK) }

        /**
         * The network watch (see [watch]): every 20 seconds, whether the phone was unlocked since it started, and its
         * networks, as the interfaces it reaches the internet by (the one it goes out by, then each with a way out of its
         * own: Wi-Fi's, mobile data's, with a VPN on top or not); when they change, the engine's update-network then and
         * three times more, as Android takes a network it joined as online (and goes out by it) only a little after it is
         * up. Arguments: the module's app.apk, its pid file.
         */
        private val WATCH = """
            apk=${'$'}1 pidfile=${'$'}2
            echo ${'$'}${'$'} > "${'$'}pidfile"
            engine() { CLASSPATH="${'$'}apk" /system/bin/app_process /system/bin dev.arcanix.manager.engine.Main "${'$'}@" > /dev/null 2>&1 < /dev/null; }
            state() {
              /system/bin/getprop sys.user.0.ce_available
              /system/bin/ip route get 8.8.8.8 2> /dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p'
              { /system/bin/ip route show table all; /system/bin/ip -6 route show table all; } 2> /dev/null | sed -n 's/^default .* dev \([^ ]*\).*/\1/p' | sort -u
            }
            last= again=0
            while :; do
              now=${'$'}(state)
              if [ "${'$'}now" != "${'$'}last" ]; then last=${'$'}now again=4; fi
              if [ ${'$'}again -gt 0 ]; then again=${'$'}((again - 1)); engine update-network; fi
              sleep 20 & wait ${'$'}!
            done
        """.trimIndent()
    }
}
