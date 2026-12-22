package dev.arcanix.manager.engine

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile

/**
 * Installing the config's apps (android.packages.nix): each APK is in Arcanix's store already (see NixApks), so a build
 * checks there is room for the installed apps, then installs them one by one, with notifications.
 *
 * The apps it installed (not the ones that were on the phone before) are listed in owned: a build removes them again,
 * keeping their data, when they leave the config, and so does the module's removal (restore).
 */
class Installer(private val data: File) {
    private val ownedFile = File(data, "owned")

    /** One app to install or update, from its APK in Arcanix's store. */
    class Step(
        val id: String,
        /** The app's name, for messages and notifications. */
        val name: String,
        val version: String,
        val code: Long,
        val apk: File,
        /** The keys the APK may be signed with: the installed app's (Android takes an update only with the same key); null for any. */
        val keys: Set<String>?,
        val installed: Device.Installed?,
    ) {
        val size: Long get() = apk.length()
    }

    /** Whether there is room for the steps: an installed app takes about twice its APK's size (the APK and its compiled code). */
    fun roomFor(steps: List<Step>): Boolean {
        if (steps.isEmpty()) return true
        val needed = steps.sumOf { it.size } * 2 + RESERVE
        val free = Device.freeBytes(data)
        if (free < needed) {
            Out.line("✘ Not enough free space: about ${Out.size(needed)} is needed, ${Out.size(free)} is free")
            return false
        }
        Out.line("Space: about ${Out.size(needed)} needed, ${Out.size(free)} free ✔")
        return true
    }

    /** Installs the steps in order; notifications say how it goes. */
    fun install(steps: List<Step>): Int {
        if (steps.isEmpty()) return 0
        val total = steps.size
        val installs = steps.count { it.installed == null }
        val title = when {
            installs == 0 -> "Updating ${apps(total)}"
            installs == total -> "Installing ${apps(total)}"
            else -> "Installing ${apps(installs)}, updating ${apps(total - installs)}"
        }
        val installed = ArrayList<String>()
        val updated = ArrayList<String>()
        for ((i, step) in steps.withIndex()) {
            Notify.progress(title, "Installing ${step.name} ${step.version}", i, total)
            val error = install(step, "[${i + 1}/$total]")
            if (error != null) {
                Out.line("✘ $error")
                Out.line("Stopped after ${installed.size + updated.size} of $total apps; building again carries on from there.")
                Notify.installed("Stopped after ${installed.size + updated.size} of ${apps(total)}", error, failed = true)
                return 1
            }
            (if (step.installed == null) installed else updated) += "${step.name} ${step.version}"
        }
        val result = when {
            installed.isEmpty() -> "Updated ${apps(updated.size)}"
            updated.isEmpty() -> "Installed ${apps(installed.size)}"
            else -> "Installed ${apps(installed.size)}, updated ${apps(updated.size)}"
        }
        Notify.installed(result, (installed + updated).joinToString(", "), failed = false)
        return 0
    }

    /** Installs one step; the error, when it fails. */
    private fun install(step: Step, label: String): String? {
        val apk = Device.archive(step.apk) ?: return "cannot read the APK of ${step.id} at ${step.apk}: not installed"
        if (apk.id != step.id) return "the APK at ${step.apk} is ${apk.id}, not ${step.id}: fix the id or the apk in the config"
        if (step.keys != null && apk.signers.none { it in step.keys }) {
            return "${step.id}'s APK is signed with ${apk.signers.joinToString(", ")}, not with the installed app's key: " +
                "Android takes an update only with the same key, so uninstall it first, or take it out of the config"
        }
        Out.line("$label Installing ${step.id} ${step.version}")
        Device.install(step.apk)?.let { return "pm could not install ${step.id}: $it" }
        val now = Device.versionCode(step.id)
        if (now != step.code) return "${step.id} is at version code $now after installing, not ${step.code}"
        if (step.installed == null) writeOwned(readOwned() + step.id)
        Out.line("$label ✔ ${if (step.installed == null) "Installed" else "Updated"} ${step.id} ${step.version}")
        return null
    }

    fun readOwned(): List<String> = if (ownedFile.isFile) ownedFile.readLines().filter { it.isNotBlank() } else emptyList()

    fun writeOwned(ids: List<String>) {
        ownedFile.parentFile?.mkdirs()
        ownedFile.writeText(ids.distinct().joinToString("") { "$it\n" })
    }

    fun forgetOwned() = ownedFile.delete()

    /** The versions the config's apps are at now, for the generation the scripts keep. */
    fun writeResolved(wanted: Collection<String>) {
        val apps = JSONArray()
        for (id in wanted) {
            val installed = Device.installed(id) ?: continue
            apps.put(JSONObject().put("id", id).put("versionCode", installed.versionCode).put("versionName", installed.versionName))
        }
        File(data, "resolved.json").writeText(apps.toString())
    }

    private fun apps(n: Int) = if (n == 1) "1 app" else "$n apps"

    companion object {
        /** Kept free besides the apps, so the phone itself never runs out of space. */
        const val RESERVE = 256L shl 20

        /** Runs [work] holding the build lock: two builds at once would install over each other. */
        fun <T> locked(data: File, work: () -> T): T {
            val lock = RandomAccessFile(File(data, "build.lock"), "rw").channel.tryLock()
                ?: throw Stop("another build is running: wait for it, then try again")
            try {
                return work()
            } finally {
                lock.release()
            }
        }
    }
}
