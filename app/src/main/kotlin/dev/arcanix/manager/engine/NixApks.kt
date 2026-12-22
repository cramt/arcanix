package dev.arcanix.manager.engine

import org.json.JSONObject
import java.io.File

/**
 * The config's apps (android.packages.nix): each with its APK in Arcanix's store (the profile's nixApks), which the
 * build fetched or built before the engine runs, as it does the config's other Nix packages. Nix checked what it is
 * (a fetchurl's hash), so nothing is downloaded or looked up here: the APK is read where it is, and installed when it
 * is newer than the app on the phone. The config names one APK, so a new one in the config is the update, and one
 * older than the app installed (a rollback) is left, as Android installs no older version over a newer.
 */
object NixApks {
    sealed class Plan {
        class Install(val step: Installer.Step) : Plan()
        class Current(val version: String) : Plan()
        class Problem(val text: String) : Plan()
    }

    /** The config's apps: package name to the APK's store path. */
    fun apps(android: JSONObject): Map<String, String> {
        val apks = android.optJSONObject("nixApks") ?: return emptyMap()
        return apks.keys().asSequence().associateWith { apks.getString(it) }
    }

    /** Whether the APK at [path] is in Arcanix's store yet: a dry run fetches no Nix packages. */
    fun fetched(data: File, path: String): Boolean = Etc.outside(data, path).exists()

    /** What a build does for app [id], whose APK is [path] in the store: install or update it, nothing, or a problem. */
    fun plan(data: File, id: String, path: String, installed: Device.Installed?): Plan {
        val file = apk(Etc.outside(data, path))
            ?: return Plan.Problem("$id: $path is not an APK, nor a folder with exactly one (is it in Arcanix's store?)")
        val apk = Device.archive(file) ?: return Plan.Problem("$id: $path cannot be read as an APK")
        if (apk.id != id) return Plan.Problem("$id: the APK at $path is ${apk.id}: fix the id or the apk in the config")
        if (installed != null && apk.versionCode <= installed.versionCode) {
            if (apk.versionCode < installed.versionCode) {
                Out.line("$id: its APK is ${apk.versionName} (code ${apk.versionCode}), older than the one installed (${installed.versionName}, code ${installed.versionCode}): Android installs no older version, so it stays")
            }
            return Plan.Current(installed.versionName)
        }
        return Plan.Install(
            Installer.Step(
                id = id, name = Device.label(id) ?: id, version = apk.versionName, code = apk.versionCode, apk = file,
                keys = installed?.signers?.takeIf { it.isNotEmpty() }, installed = installed,
            ),
        )
    }

    /** The APK at [path]: the file itself, or the only one in the folder. */
    private fun apk(path: File): File? = when {
        path.isFile -> path
        path.isDirectory -> path.listFiles { f -> f.isFile && f.name.endsWith(".apk", ignoreCase = true) }?.singleOrNull()
        else -> null
    }
}
