/*
 * Adapted from DAVx⁵ (davx5-ose 4.5.21, GNU GPL 3.0): its ProductIds, naming Arcanix.
 */

package dev.arcanix.manager.dav

import android.content.Context
import at.bitfire.synctools.icalendar.ical4jVersion
import ezvcard.Ezvcard

/**
 * How the sync names itself: to servers (User-Agent), and in the iCalendars and vCards it writes (PRODID). [context]
 * gives the app's version; there is none in the engine, which only looks at servers.
 */
class ProductIds(context: Context?) {

    private val versionName = context?.let {
        runCatching { it.packageManager.getPackageInfo(it.packageName, 0).versionName }.getOrNull()
    } ?: "unknown"

    val httpUserAgent = "Arcanix/$versionName (DAVx5 sync; dev.arcanix.manager)"

    val iCalProdId = "Arcanix/$versionName ical4j/$ical4jVersion"
    val vCardProdId = "+//IDN arcanix.dev//Arcanix/$versionName ez-vcard/${Ezvcard.VERSION}"

}
