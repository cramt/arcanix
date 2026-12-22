package dev.arcanix.manager.engine

import org.json.JSONObject
import java.io.File

/**
 * Makes the phone match the profile: its apps (android.packages, each an APK from Nix: see NixApks), their settings (android.apps), the apps that came with the phone to remove (android.apps.<app>.debloat) and the
 * phone's own settings (android.system), the secrets (android.secrets), the calendar and contacts accounts (android.caldav) and the services (android.units, from the config's systemd.services), in nixos-rebuild's order: first the plan and every check, and when one fails
 * nothing changes (the config's own system.preSwitchChecks among them); then the secrets (see Secrets: [incoming] holds the ones a PC sent), the apps (see Installer), the settings of apps (see AppSettings), the debloat (see Debloat),
 * the system settings (see SystemSettings), the calendar and contacts accounts (see Caldav), the activation scripts (see Activation), the services (see Units), and the apps that left the config removed, their data kept.
 * With android.strict the apps on no list go too (hidden), last, and the ones it hid that come back go first, before the installs (see Strict).
 */
class Apply(private val data: File, private val incoming: File? = null) {
    private val installer = Installer(data)

    fun run(profile: File, dryRun: Boolean): Int = Installer.locked(data) { apply(profile, dryRun) }

    private fun apply(profile: File, dryRun: Boolean): Int {
        // Until the first unlock Android keeps the apps' own settings (languages, services, data) out of reach, and they
        // would read as unset: changed back for nothing, and remembered wrong as what they were.
        if (!Device.unlocked()) {
            throw Stop("the phone was not unlocked since it started, and until then Android keeps the apps' settings out of reach: unlock it once, then build")
        }
        val android = JSONObject(profile.readText()).getJSONObject("android")
        val apps = android.optJSONObject("apps") ?: JSONObject()
        // The apps that came with the phone to remove (debloat), and the settings of the others.
        val debloated = apps.keys().asSequence().filter { apps.getJSONObject(it).optBoolean("debloat") }.toList()
        val appSettings = JSONObject(apps.toString()).apply { debloated.forEach { remove(it) } }
        val nixApks = NixApks.apps(android)
        val ids = nixApks.keys.toList()
        // The ones removed by hand since the last build are no longer the module's.
        val owned = installer.readOwned().filter { Device.versionCode(it) != null }
        // android.strict: the apps on no list go, but for keep's and those the config needs otherwise: a user's app
        // (users.users.<name>.androidApp).
        val appsOfUsers = android.optJSONObject("users")?.optJSONArray("apps")?.let { list -> (0 until list.length()).map { list.getJSONObject(it).getString("app") } }.orEmpty()
        val strict = Strict(data, android.optJSONObject("strict"), appsOfUsers.toSet())

        val steps = ArrayList<Installer.Step>()
        val upToDate = ArrayList<String>()
        // The config's apps already on the phone as its APK has them: the config's from now on, as if this build had
        // installed them, so one that leaves the config goes (an app installed before, by hand or by another tool).
        val current = ArrayList<String>()
        val problems = ArrayList<String>()
        // A dry run fetches no Nix packages: an APK Nix has not fetched or built yet is the build's to fetch first.
        val toFetch = ArrayList<String>()
        for ((id, path) in nixApks) {
            if (dryRun && !NixApks.fetched(data, path)) {
                toFetch += id
                continue
            }
            when (val plan = NixApks.plan(data, id, path, Device.installed(id) ?: strict.hidden(id))) {
                is NixApks.Plan.Install -> steps += plan.step
                is NixApks.Plan.Current -> {
                    upToDate += "$id ${plan.version}"
                    current += id
                }
                is NixApks.Plan.Problem -> problems += plan.text
            }
        }
        // (One strict keeps stays, if the module installed it too.)
        val removals = owned.filter { it !in ids && it !in strict.keep.orEmpty() }
        val toInstall = steps.filter { it.installed == null }
        val toUpdate = steps.filter { it.installed != null }

        Out.line("Apps in the config: ${ids.size}")
        if (toInstall.isNotEmpty()) {
            Out.line("To install (${toInstall.size}):")
            toInstall.forEach { Out.line("  ${it.id}  ${it.version}  ${Out.size(it.size)}  (${it.name})") }
        }
        if (toFetch.isNotEmpty()) {
            Out.line("To fetch first (${toFetch.size}, from Nix; a dry run fetches no Nix packages, so the build fetches their APKs, then installs each one newer than the app installed):")
            toFetch.forEach { Out.line("  $it") }
        }
        if (toUpdate.isNotEmpty()) {
            Out.line("To update (${toUpdate.size}):")
            toUpdate.forEach { Out.line("  ${it.id}  ${it.installed!!.versionName} -> ${it.version}  ${Out.size(it.size)}") }
        }
        if (removals.isNotEmpty()) {
            Out.line("To remove (${removals.size}, they left the config; their data is kept):")
            removals.forEach { Out.line("  $it") }
        }
        if (upToDate.isNotEmpty()) Out.line("Up to date (${upToDate.size}): ${upToDate.joinToString(", ")}")
        val debloat = Debloat(data)
        debloat.plan(debloated, homeApp(apps), problems)
        val keyboardApp = android.optJSONObject("system")?.optString("keyboard").orEmpty().substringBefore('/').takeIf { it.isNotEmpty() && it != "null" }
        strict.plan(ids.toSet(), removals.toSet(), homeApp(apps), keyboardApp, problems)
        // An app being removed (left the config, debloated, or on no list with strict) gets no settings.
        val leaving = removals.toSet() + debloat.removing + strict.removing
        // The apps strict brings back are installed by this build too.
        val installing = toInstall.map { it.id }.toSet() + strict.bringingBack + toFetch.filter { Device.installed(it) == null }
        val settings = AppSettings(data)
        settings.plan(appSettings, installing, leaving, problems)
        val system = SystemSettings(data)
        system.plan(android.optJSONObject("system"), installing, problems)
        val secrets = Secrets(data, incoming)
        secrets.plan(android.optJSONArray("secrets"), problems)
        // (Its passwords are secrets: those changing are told to it.)
        val caldav = Caldav(data)
        caldav.plan(android.optJSONObject("caldav"), secrets.changing, installing - leaving, problems)
        // What the earlier services.davx5 set in DAVx⁵, given back.
        val davx5 = Davx5(data)
        davx5.plan()
        val units = Units(data)
        units.plan(android.optJSONObject("units"), problems, secrets.changing, android.optJSONObject("timers"), android.optJSONObject("paths"))
        val adb = Adb(data)
        adb.plan(android.optJSONObject("adb"), problems)
        // The users of apps (users.users.<name>.androidApp) take their app's uid: the app is here, or this build installs it.
        android.optJSONObject("users")?.optJSONArray("apps")?.let { list ->
            val coming = installing - leaving
            for (i in 0 until list.length()) {
                val user = list.getJSONObject(i)
                val app = user.getString("app")
                if (app in leaving || (app !in coming && Device.uid(app) == null)) {
                    problems += "users.users.${user.getString("name")}.androidApp: $app is not on the phone (nor installed by this build)"
                }
            }
        }
        // The data of the apps it installs, and the apps backed up with their APK that are not here, from backups (with
        // strict, only those it keeps: the rest would go again).
        val backup = Backup.of(data, android)
        backup?.planRestore(toInstall.associate { it.id to it.code }, ids.toSet() + debloated, strict.keep, strict.bringingBack)
        // The config's own checks (system.preSwitchChecks), before anything changes: one that fails stops the build.
        val activation = Activation(data)
        activation.check(android, profile, dryRun, problems)
        if (problems.isNotEmpty()) {
            Out.line("✘ Cannot build:")
            problems.forEach { Out.line("  - $it") }
            return 2
        }
        // What changes, in one line, for what the build tells the app at its end (switch_to in common.sh).
        val parts = listOfNotNull(
            "app settings".takeIf { settings.changes }, "apps that came with the phone".takeIf { debloat.changes },
            "system settings".takeIf { system.changes }, "secrets".takeIf { secrets.changes }, "services".takeIf { units.changes },
            "adb".takeIf { adb.changes }, "data from backups".takeIf { backup?.changes == true }, "calendar and contacts accounts".takeIf { caldav.changes },
            "DAVx⁵'s setting".takeIf { davx5.changes },
        )
        writeSummary(dryRun, toInstall.size, toUpdate.size, removals.size + strict.removing.size, strict.bringingBack.size, parts)
        if (steps.isEmpty() && removals.isEmpty() && !strict.changes && !settings.changes && !debloat.changes && !system.changes && !secrets.changes && !units.changes && !adb.changes && backup?.changes != true && !caldav.changes && !davx5.changes) {
            Out.line("Nothing to change")
            if (dryRun) {
                activation.apply(android, dryRun = true)
                return 0
            }
            // Root's shell follows environment.systemPackages, which changes no unit.
            units.prepare(android)
            // The activation scripts run with every build, as on NixOS.
            val scriptsFailed = activation.apply(android, dryRun = false)
            finish(ids, current)
            return if (scriptsFailed > 0) APPLIED_WITH_FAILURES else 0
        }
        if (!installer.roomFor(steps)) return 2
        if (dryRun) {
            // (A dry run's activation scripts may fail: it tells, and changes nothing either way.)
            activation.apply(android, dryRun = true)
            return 0
        }

        // The secrets first: what reads them (a service) may start below.
        if (secrets.apply() != 0) return 1
        // What the installs go by (an app verifier's checks), before them.
        var failed = system.applyBeforeInstalls()
        // The apps strict hid that come back, as they were: before the installs, as a list that has one now may update it.
        failed += strict.bringBack()
        val status = installer.install(steps)
        if (status != 0) return status
        // Their data before their settings and before anything starts them.
        failed += backup?.applyRestore() ?: 0
        // The calendar and contacts accounts that go, with what they have not synced yet synced first: before the app
        // settings take Arcanix's calendar and contacts permissions back.
        failed += caldav.applyRemovals()
        failed += settings.apply(appSettings, leaving)
        // An app that came with the phone keeps its data while removed: it gets its settings from before back first.
        for (id in debloat.removing) failed += settings.restoreApp(id)
        failed += debloat.apply()
        failed += system.apply()
        failed += adb.apply()
        // With Arcanix's app given the calendar and contacts (its settings) and the secrets in place.
        failed += caldav.apply()
        failed += davx5.apply()
        units.prepare(android)
        // The activation scripts (and the undo of those that left), with the users, /etc and tmpfiles' folders in place,
        // before the services start or start again, as on NixOS.
        val scriptsFailed = activation.apply(android, dryRun = false)
        val unitsFailed = units.apply(android)
        // (One Android does not remove, a device admin, stays on the list: the next build tries again, and the rest of
        // this one is the phone's all the same.)
        val removed = removals.filter { id ->
            if (Device.uninstallKeepingData(id)) {
                installer.writeOwned(installer.readOwned() - id)
                Out.line("✔ Removed $id (its data is kept: installing it again brings it back)")
                true
            } else {
                Out.line("✘ Could not remove $id")
                false
            }
        }
        settings.forgetRemoved(removed)
        // The apps on no list (strict), last, when what takes over from them (a home app, a keyboard) is in place: each
        // gets its settings from before back first, as a debloated app does, since it may come back.
        for (id in strict.removing) failed += settings.restoreApp(id)
        val notRemoved = removals.size - removed.size + strict.remove()
        finish(ids, current)
        adb.restartLater()
        if (failed > 0 || unitsFailed > 0 || notRemoved > 0) {
            val what = listOfNotNull(
                failed.takeIf { it > 0 }?.let { if (it == 1) "1 setting did not take" else "$it settings did not take" },
                unitsFailed.takeIf { it > 0 }?.let { if (it == 1) "1 service failed" else "$it services failed" },
                notRemoved.takeIf { it > 0 }?.let { if (it == 1) "1 app could not be removed" else "$it apps could not be removed" },
            )
            Out.line("${what.joinToString(" and ")} (see above); building again tries again.")
            return APPLIED_WITH_FAILURES
        }
        // (The rest is done: an activation script that failed is told above, as NixOS's switch tells it.)
        return if (scriptsFailed > 0) APPLIED_WITH_FAILURES else 0
    }

    /** The summary of a build's changes, in $DATA/tmp/summary: "2 apps installed, 1 updated, system settings". */
    private fun writeSummary(dryRun: Boolean, installs: Int, updates: Int, removals: Int, comebacks: Int, parts: List<String>) {
        val apps = { n: Int -> if (n == 1) "1 app" else "$n apps" }
        val counts = if (dryRun) {
            listOfNotNull(installs.takeIf { it > 0 }?.let { "${apps(it)} to install" }, updates.takeIf { it > 0 }?.let { "${apps(it)} to update" }, removals.takeIf { it > 0 }?.let { "${apps(it)} to remove" }, comebacks.takeIf { it > 0 }?.let { "${apps(it)} to bring back" })
        } else {
            listOfNotNull(installs.takeIf { it > 0 }?.let { "${apps(it)} installed" }, updates.takeIf { it > 0 }?.let { "${apps(it)} updated" }, removals.takeIf { it > 0 }?.let { "${apps(it)} removed" }, comebacks.takeIf { it > 0 }?.let { "${apps(it)} brought back" })
        }
        val all = counts + parts
        val text = when {
            all.isEmpty() -> "Nothing to change"
            dryRun -> "It would change: " + all.joinToString(", ")
            else -> "Changed: " + all.joinToString(", ")
        }
        runCatching { File(data, "tmp").apply { mkdirs() }.resolve("summary").writeText(text + "\n") }
    }

    /** The app the config makes the home app (android.apps.<app>.defaultFor = [ "home" ]), if any. */
    private fun homeApp(apps: JSONObject): String? = apps.keys().asSequence().firstOrNull { app ->
        apps.getJSONObject(app).optJSONArray("defaultFor")?.let { roles -> (0 until roles.length()).any { roles.getString(it) == "home" } } == true
    }

    /**
     * The config's apps that were up to date taken as the module's, the versions for the generation, and the update
     * check's network watch, from the first build on.
     */
    private fun finish(ids: List<String>, current: List<String>) {
        val owned = installer.readOwned()
        if (!current.all { it in owned }) installer.writeOwned(owned + current)
        installer.writeResolved(ids)
        Updates.watch(data)
    }

    /**
     * Brings back the apps it removed (strict's and debloat's), gives back every app setting and
     * system setting the module changed, and removes the apps it installed, keeping their data: the module is being removed.
     */
    fun restore(): Int {
        var failed = Strict(data).restoreAll()
        failed += Debloat(data).restoreAll()
        failed += AppSettings(data).restoreAll()
        failed += SystemSettings(data).restoreAll()
        failed += Davx5(data).restore()
        // The activation scripts' undos, in Arcanix's view, before the services and the view go.
        failed += Activation(data).undoAll()
        failed += Units(data).removeAll()
        Updates.unwatch(data)
        failed += Adb(data).restore()
        for (id in installer.readOwned()) {
            if (Device.uninstallKeepingData(id)) Out.line("✔ Removed $id (its data is kept)") else Out.line("✘ Could not remove $id")
        }
        installer.forgetOwned()
        return if (failed > 0) 1 else 0
    }

    companion object {
        /**
         * The engine's status for a build applied whole, in which a setting, a service or an activation script failed:
         * it is the phone's build all the same (switch_to in common.sh), as NixOS's switch tells of units that failed.
         */
        const val APPLIED_WITH_FAILURES = 3
    }
}
