package com.bsquared.collabrater

import android.app.Activity
import com.google.android.play.core.assetpacks.AssetPackManagerFactory
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.model.AssetPackStatus
import io.flutter.plugin.common.MethodChannel

/** Voices and ears that Google Play keeps for us. One piece of code for every language: the app only says the name of the pack. */
class Packs(private val activity: Activity) {
    private val play by lazy { AssetPackManagerFactory.getInstance(activity) }
    private val begun = mutableSetOf<String>()
    private val broken = mutableSetOf<String>()
    private var asked = false
    private val failed = mapOf("failed" to true)

    /** Says where the pack is, or starts to fetch it and says how far that is. The app asks again every second. */
    fun state(name: String, result: MethodChannel.Result) {
        try {
            val place = play.getPackLocation(name)?.assetsPath()
            if (place != null) {
                result.success(mapOf("place" to place))
                return
            }
            play.getPackStates(listOf(name))
                .addOnSuccessListener { all -> result.success(step(name, all.packStates()[name])) }
                .addOnFailureListener { result.success(failed) }
        } catch (_: Exception) {
            result.success(failed) // No Google Play on this device.
        }
    }

    private fun step(name: String, pack: AssetPackState?): Map<String, Any> {
        val status = pack?.status() ?: AssetPackStatus.UNKNOWN
        val waits = status == AssetPackStatus.WAITING_FOR_WIFI || status == AssetPackStatus.REQUIRES_USER_CONFIRMATION
        val goes = status == AssetPackStatus.PENDING || status == AssetPackStatus.DOWNLOADING ||
            status == AssetPackStatus.TRANSFERRING || status == AssetPackStatus.COMPLETED
        val stopped = status == AssetPackStatus.FAILED || status == AssetPackStatus.CANCELED
        if (waits) {
            // Without Wi-Fi, Google asks the user first when a pack is large. It asks once, and otherwise waits for Wi-Fi.
            if (!asked) {
                asked = true
                play.showConfirmationDialog(activity)
            }
        } else if (goes) {
            begun.add(name)
        } else if (begun.add(name)) {
            play.fetch(listOf(name)).addOnFailureListener { broken.add(name) }
        } else if (broken.remove(name) || stopped) {
            // It had begun and then stopped. The user is told, and can try again.
            begun.remove(name)
            return failed
        }
        return mapOf("got" to (pack?.bytesDownloaded() ?: 0L), "all" to (pack?.totalBytesToDownload() ?: 0L))
    }

    /** The app has its own copy now, so Google's is not needed twice. */
    fun drop(name: String) {
        try {
            play.removePack(name)
        } catch (_: Exception) {
            // Then it only takes more room.
        }
    }
}
