package com.kobani4k.app.tv.utils

import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.tv.TvContract
import android.net.Uri
import android.os.Build
import android.util.Log
import androidx.tvprovider.media.tv.Channel
import androidx.tvprovider.media.tv.ChannelLogoUtils
import androidx.tvprovider.media.tv.PreviewChannel
import androidx.tvprovider.media.tv.PreviewChannelHelper
import androidx.tvprovider.media.tv.PreviewProgram
import androidx.tvprovider.media.tv.TvContractCompat
import com.kobani4k.app.R
import com.kobani4k.app.tv.TvMainActivity
import com.kobani4k.app.tv.data.TvChannel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

object TvLauncherHelper {
    private const val TAG = "TvLauncherHelper"
    private const val CHANNEL_NAME = "KOBANI 4K Live"
    private const val CHANNEL_DESC = "Featured & Live Sports Channels"

    suspend fun syncChannelsToHomeScreen(context: Context, channels: List<TvChannel>) = withContext(Dispatchers.IO) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return@withContext
        }

        try {
            val helper = PreviewChannelHelper(context)
            val existingChannels = helper.allChannels

            var targetChannelId: Long = -1L
            for (ch in existingChannels) {
                if (ch.displayName == CHANNEL_NAME) {
                    targetChannelId = ch.id
                    break
                }
            }

            if (targetChannelId == -1L) {
                // Create our Preview Channel on Android TV Launcher
                val previewChannel = PreviewChannel.Builder()
                    .setDisplayName(CHANNEL_NAME)
                    .setDescription(CHANNEL_DESC)
                    .setAppLinkIntentUri(Uri.parse("kobani4k://home"))
                    .build()

                targetChannelId = helper.publishChannel(previewChannel)
                TvContractCompat.requestChannelBrowsable(context, targetChannelId)

                // Set App Logo as Channel Logo
                try {
                    val appLogo = BitmapFactory.decodeResource(context.resources, R.mipmap.ic_launcher)
                    if (appLogo != null) {
                        ChannelLogoUtils.storeChannelLogo(context, targetChannelId, appLogo)
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to set channel logo", e)
                }
            }

            if (targetChannelId <= 0L) return@withContext

            // Clear old programs
            try {
                context.contentResolver.delete(
                    TvContractCompat.PreviewPrograms.CONTENT_URI,
                    "${TvContractCompat.PreviewPrograms.COLUMN_CHANNEL_ID} = ?",
                    arrayOf(targetChannelId.toString())
                )
            } catch (_: Exception) {}

            val topChannels = channels.filter { !it.isMovie() && it.url.isNotEmpty() }.take(10)
            var weight = 100

            for (ch in topChannels) {
                val intent = Intent(context, TvMainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    val safeUrl = if (!ch.drmScheme.isNullOrEmpty() && !ch.drmLicense.isNullOrEmpty()) {
                        "${ch.url}|drmScheme=${ch.drmScheme}&drmLicense=${ch.drmLicense}"
                    } else {
                        ch.url
                    }
                    val safeLogo = ch.logo ?: ""
                    data = Uri.parse("kobani4k://play?name=${Uri.encode(ch.name)}&url=${Uri.encode(safeUrl)}&logo=${Uri.encode(safeLogo)}")
                }

                val programBuilder = PreviewProgram.Builder()
                    .setChannelId(targetChannelId)
                    .setTitle(ch.name)
                    .setDescription(if (ch.group.isNotEmpty()) ch.group else "Live Stream")
                    .setWeight(weight--)
                    .setType(TvContractCompat.PreviewPrograms.TYPE_CHANNEL)
                    .setIntent(intent)

                if (!ch.logo.isNullOrEmpty()) {
                    programBuilder.setPosterArtUri(Uri.parse(ch.logo))
                }

                val program = programBuilder.build()
                try {
                    helper.publishPreviewProgram(program)
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to publish program for ${ch.name}", e)
                }
            }
            Log.d(TAG, "Published ${topChannels.size} live channels to Android TV Home Launcher")
        } catch (e: Exception) {
            Log.e(TAG, "Error syncing preview channels to TV home", e)
        }
    }
}
