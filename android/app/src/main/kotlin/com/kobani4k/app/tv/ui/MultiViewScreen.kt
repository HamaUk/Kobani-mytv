package com.kobani4k.app.tv.ui

import android.content.Context
import android.net.Uri
import android.view.KeyEvent
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.drm.DefaultDrmSessionManager
import androidx.media3.exoplayer.drm.FrameworkMediaDrm
import androidx.media3.exoplayer.drm.LocalMediaDrmCallback
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import androidx.tv.material3.*
import coil.compose.AsyncImage
import com.kobani4k.app.tv.data.AppPreferences
import com.kobani4k.app.tv.data.LocalCatalogue
import com.kobani4k.app.tv.data.SortManager
import com.kobani4k.app.tv.data.TvChannel
import com.kobani4k.app.tv.data.TvChannelGroup
import com.kobani4k.app.tv.ui.Locales
import com.kobani4k.app.tv.ui.theme.UltraTokens
import com.kobani4k.app.tv.ui.theme.scaleOnFocus
import com.kobani4k.player.StreamResolver
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.UUID

enum class MultiViewMode {
    DUAL,   // 2 screens side-by-side (50/50)
    TRIPLE, // 3 screens (1 large on left + 2 stacked on right)
    QUAD    // 4 screens (2x2 grid)
}

data class MultiViewGroupItem(
    val id: String,
    val name: String,
    val count: Int,
    val icon: ImageVector,
    val iconUrl: String = ""
)

@OptIn(UnstableApi::class, ExperimentalTvMaterial3Api::class)
@Composable
fun MultiViewScreen(
    onBack: () -> Unit,
    onOpenSinglePlayer: (TvChannel) -> Unit
) {
    val context = LocalContext.current
    val prefs = remember { AppPreferences(context) }
    val appLanguage by remember { mutableStateOf(prefs.appLanguage) }
    val favoriteChannels by remember { mutableStateOf(prefs.favoriteChannels) }

    var allChannels by remember { mutableStateOf<List<TvChannel>>(emptyList()) }
    var allGroups by remember { mutableStateOf<List<TvChannelGroup>>(emptyList()) }
    var isLoadingChannels by remember { mutableStateOf(true) }

    var viewMode by remember { mutableStateOf(MultiViewMode.QUAD) }
    var activeTileIndex by remember { mutableIntStateOf(0) }
    var showChannelPickerForTile by remember { mutableStateOf<Int?>(null) }
    var showActionMenuForTile by remember { mutableStateOf<Int?>(null) }

    // State for the 4 split-screen slots
    val selectedChannels = remember { mutableStateListOf<TvChannel?>(null, null, null, null) }

    // Focus Requesters for main grid tiles
    val tileFocusRequesters = remember { List(4) { FocusRequester() } }

    // Load Live Channels — bundled catalogue, no PocketBase round trip
    LaunchedEffect(Unit) {
        isLoadingChannels = true
        val groups = LocalCatalogue.groups(context)
        val channels = LocalCatalogue.all(context)
        allGroups = groups
        val liveChannels = channels.filter { !it.isMovie() && it.url.isNotEmpty() }
        allChannels = liveChannels
        isLoadingChannels = false

        if (liveChannels.isNotEmpty()) {
            for (i in 0 until 4) {
                if (i < liveChannels.size) {
                    selectedChannels[i] = liveChannels[i]
                }
            }
        }

        // Initial remote DPAD focus onto Tile 0
        delay(120)
        runCatching { tileFocusRequesters[0].requestFocus() }
    }

    // Handle Back button
    BackHandler {
        if (showActionMenuForTile != null) {
            val prevTile = showActionMenuForTile ?: 0
            showActionMenuForTile = null
            tileFocusRequesters.getOrNull(prevTile)?.let {
                runCatching { it.requestFocus() }
            }
        } else if (showChannelPickerForTile != null) {
            val prevTile = showChannelPickerForTile ?: 0
            showChannelPickerForTile = null
            tileFocusRequesters.getOrNull(prevTile)?.let {
                runCatching { it.requestFocus() }
            }
        } else {
            onBack()
        }
    }

    val isModalActive = (showChannelPickerForTile != null || showActionMenuForTile != null)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0C12))
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 24.dp, vertical = 16.dp)
        ) {
            // ── Top Header Controls ──
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color(0xFF181B26))
                            .border(1.dp, Color(0xFF2E3346), RoundedCornerShape(10.dp)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.GridView,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                    Spacer(Modifier.width(12.dp))
                    Column {
                        Text(
                            text = Locales.getString("mv_title", appLanguage),
                            color = Color.White,
                            fontSize = 17.sp,
                            fontWeight = FontWeight.Bold,
                            letterSpacing = 0.5.sp
                        )
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                text = when (viewMode) {
                                    MultiViewMode.DUAL -> Locales.getString("mv_mode_2", appLanguage)
                                    MultiViewMode.TRIPLE -> Locales.getString("mv_mode_3", appLanguage)
                                    MultiViewMode.QUAD -> Locales.getString("mv_mode_4", appLanguage)
                                },
                                color = UltraTokens.Accent,
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = "•  ${Locales.getString("mv_audio_on", appLanguage)}: ${Locales.getString("mv_screen", appLanguage)} ${activeTileIndex + 1}",
                                color = Color.White.copy(alpha = 0.55f),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Normal
                            )
                        }
                    }
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    // Mode: Dual (2 Screens)
                    MultiViewHeaderButton(
                        icon = Icons.Rounded.ViewSidebar,
                        label = Locales.getString("mv_mode_2", appLanguage),
                        isSelected = (viewMode == MultiViewMode.DUAL),
                        onClick = { viewMode = MultiViewMode.DUAL }
                    )

                    // Mode: Triple (3 Screens)
                    MultiViewHeaderButton(
                        icon = Icons.Rounded.ViewQuilt,
                        label = Locales.getString("mv_mode_3", appLanguage),
                        isSelected = (viewMode == MultiViewMode.TRIPLE),
                        onClick = { viewMode = MultiViewMode.TRIPLE }
                    )

                    // Mode: Quad (4 Screens)
                    MultiViewHeaderButton(
                        icon = Icons.Rounded.GridView,
                        label = Locales.getString("mv_mode_4", appLanguage),
                        isSelected = (viewMode == MultiViewMode.QUAD),
                        onClick = { viewMode = MultiViewMode.QUAD }
                    )

                    // Fullscreen active tile button
                    MultiViewHeaderButton(
                        icon = Icons.Rounded.Fullscreen,
                        label = Locales.getString("mv_fullscreen", appLanguage),
                        isSelected = false,
                        onClick = {
                            val activeCh = selectedChannels.getOrNull(activeTileIndex)
                            if (activeCh != null && activeCh.url.isNotEmpty()) {
                                onOpenSinglePlayer(activeCh)
                            }
                        }
                    )
                }
            }

            // ── Multi-View Video Layout Grid ──
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
            ) {
                when (viewMode) {
                    MultiViewMode.DUAL -> {
                        // 2 Screens side by side (Indices 0, 1) — Balanced 16:9 widescreen layout
                        Row(
                            modifier = Modifier.fillMaxSize(),
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            for (i in 0..1) {
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .aspectRatio(16f / 9f)
                                ) {
                                    MultiViewPlayerTile(
                                        tileIndex = i,
                                        channel = selectedChannels.getOrNull(i),
                                        isActiveAudio = (activeTileIndex == i),
                                        isDrawerOpen = isModalActive,
                                        focusRequester = tileFocusRequesters[i],
                                        appLanguage = appLanguage,
                                        onFocused = { activeTileIndex = i },
                                        onTileClicked = {
                                            if (selectedChannels.getOrNull(i) == null) {
                                                showChannelPickerForTile = i
                                            } else {
                                                showActionMenuForTile = i
                                            }
                                        },
                                        onExpandFullscreen = {
                                            selectedChannels.getOrNull(i)?.let { onOpenSinglePlayer(it) }
                                        },
                                        onClearSlot = { selectedChannels[i] = null }
                                    )
                                }
                            }
                        }
                    }

                    MultiViewMode.TRIPLE -> {
                        // 3 Screens (1 Primary Left + 2 Stacked Right) — Balanced 16:9 widescreen layout
                        Row(
                            modifier = Modifier.fillMaxSize(),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            // Primary Large Screen (Index 0)
                            Box(
                                modifier = Modifier
                                    .weight(1.6f)
                                    .fillMaxHeight(),
                                contentAlignment = Alignment.Center
                            ) {
                                Box(modifier = Modifier.aspectRatio(16f / 9f)) {
                                    MultiViewPlayerTile(
                                        tileIndex = 0,
                                        channel = selectedChannels.getOrNull(0),
                                        isActiveAudio = (activeTileIndex == 0),
                                        isDrawerOpen = isModalActive,
                                        focusRequester = tileFocusRequesters[0],
                                        appLanguage = appLanguage,
                                        onFocused = { activeTileIndex = 0 },
                                        onTileClicked = {
                                            if (selectedChannels.getOrNull(0) == null) {
                                                showChannelPickerForTile = 0
                                            } else {
                                                showActionMenuForTile = 0
                                            }
                                        },
                                        onExpandFullscreen = {
                                            selectedChannels.getOrNull(0)?.let { onOpenSinglePlayer(it) }
                                        },
                                        onClearSlot = { selectedChannels[0] = null }
                                    )
                                }
                            }

                            // 2 Stacked Sub Screens (Indices 1 & 2)
                            Column(
                                modifier = Modifier
                                    .weight(1f)
                                    .fillMaxHeight(),
                                verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
                            ) {
                                for (i in 1..2) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .aspectRatio(16f / 9f)
                                    ) {
                                        MultiViewPlayerTile(
                                            tileIndex = i,
                                            channel = selectedChannels.getOrNull(i),
                                            isActiveAudio = (activeTileIndex == i),
                                            isDrawerOpen = isModalActive,
                                            focusRequester = tileFocusRequesters[i],
                                            appLanguage = appLanguage,
                                            onFocused = { activeTileIndex = i },
                                            onTileClicked = {
                                                if (selectedChannels.getOrNull(i) == null) {
                                                    showChannelPickerForTile = i
                                                } else {
                                                    showActionMenuForTile = i
                                                }
                                            },
                                            onExpandFullscreen = {
                                                selectedChannels.getOrNull(i)?.let { onOpenSinglePlayer(it) }
                                            },
                                            onClearSlot = { selectedChannels[i] = null }
                                        )
                                    }
                                }
                            }
                        }
                    }

                    MultiViewMode.QUAD -> {
                        // 4 Screens (2x2 Grid: 0,1 on top; 2,3 on bottom)
                        Column(
                            modifier = Modifier.fillMaxSize(),
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            // Top Row: 0, 1
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                for (i in 0..1) {
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .fillMaxHeight()
                                    ) {
                                        MultiViewPlayerTile(
                                            tileIndex = i,
                                            channel = selectedChannels.getOrNull(i),
                                            isActiveAudio = (activeTileIndex == i),
                                            isDrawerOpen = isModalActive,
                                            focusRequester = tileFocusRequesters[i],
                                            appLanguage = appLanguage,
                                            onFocused = { activeTileIndex = i },
                                            onTileClicked = {
                                                if (selectedChannels.getOrNull(i) == null) {
                                                    showChannelPickerForTile = i
                                                } else {
                                                    showActionMenuForTile = i
                                                }
                                            },
                                            onExpandFullscreen = {
                                                selectedChannels.getOrNull(i)?.let { onOpenSinglePlayer(it) }
                                            },
                                            onClearSlot = { selectedChannels[i] = null }
                                        )
                                    }
                                }
                            }

                            // Bottom Row: 2, 3
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                for (i in 2..3) {
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .fillMaxHeight()
                                    ) {
                                        MultiViewPlayerTile(
                                            tileIndex = i,
                                            channel = selectedChannels.getOrNull(i),
                                            isActiveAudio = (activeTileIndex == i),
                                            isDrawerOpen = isModalActive,
                                            focusRequester = tileFocusRequesters[i],
                                            appLanguage = appLanguage,
                                            onFocused = { activeTileIndex = i },
                                            onTileClicked = {
                                                if (selectedChannels.getOrNull(i) == null) {
                                                    showChannelPickerForTile = i
                                                } else {
                                                    showActionMenuForTile = i
                                                }
                                            },
                                            onExpandFullscreen = {
                                                selectedChannels.getOrNull(i)?.let { onOpenSinglePlayer(it) }
                                            },
                                            onClearSlot = { selectedChannels[i] = null }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── Bottom TV DPAD Guidance Bar ──
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 10.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = Locales.getString("mv_hint", appLanguage),
                    color = Color.White.copy(alpha = 0.5f),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        //  QUICK TILE ACTION MODAL MENU (CLEAN MATTE DESIGN)
        // ═══════════════════════════════════════════════════════════════════
        val actionTile = showActionMenuForTile
        val currentChannel = if (actionTile != null) selectedChannels.getOrNull(actionTile) else null
        if (actionTile != null && currentChannel != null) {
            TileActionMenuModal(
                tileIndex = actionTile,
                channel = currentChannel,
                isActiveAudio = (activeTileIndex == actionTile),
                appLanguage = appLanguage,
                onActionChangeChannel = {
                    showActionMenuForTile = null
                    showChannelPickerForTile = actionTile
                },
                onActionFullscreen = {
                    showActionMenuForTile = null
                    onOpenSinglePlayer(currentChannel)
                },
                onActionSetAudio = {
                    activeTileIndex = actionTile
                    showActionMenuForTile = null
                    tileFocusRequesters.getOrNull(actionTile)?.let {
                        runCatching { it.requestFocus() }
                    }
                },
                onActionClear = {
                    selectedChannels[actionTile] = null
                    showActionMenuForTile = null
                    tileFocusRequesters.getOrNull(actionTile)?.let {
                        runCatching { it.requestFocus() }
                    }
                },
                onDismiss = {
                    showActionMenuForTile = null
                    tileFocusRequesters.getOrNull(actionTile)?.let {
                        runCatching { it.requestFocus() }
                    }
                }
            )
        }

        // ═══════════════════════════════════════════════════════════════════
        //  GROUP ➔ CHANNELS TWO-STEP SELECTOR DRAWER
        // ═══════════════════════════════════════════════════════════════════
        val targetTile = showChannelPickerForTile
        if (targetTile != null) {
            ChannelPickerDrawerModal(
                targetTile = targetTile,
                allChannels = allChannels,
                allGroups = allGroups,
                favoriteChannels = favoriteChannels,
                appLanguage = appLanguage,
                onChannelSelected = { ch ->
                    selectedChannels[targetTile] = ch
                    showChannelPickerForTile = null
                    // Regain focus on the updated tile
                    tileFocusRequesters.getOrNull(targetTile)?.let {
                        runCatching { it.requestFocus() }
                    }
                },
                onDismiss = {
                    showChannelPickerForTile = null
                    tileFocusRequesters.getOrNull(targetTile)?.let {
                        runCatching { it.requestFocus() }
                    }
                }
            )
        }
    }
}

// ═══════════════════════════════════════════════════════════════════
//  CLEAN AUDIO EQUALIZER BARS
// ═══════════════════════════════════════════════════════════════════
@Composable
private fun CleanAudioWave(
    modifier: Modifier = Modifier,
    barColor: Color = Color.White
) {
    val infiniteTransition = rememberInfiniteTransition(label = "audioWave")
    val bar1Height by infiniteTransition.animateFloat(
        initialValue = 4f,
        targetValue = 13f,
        animationSpec = infiniteRepeatable(
            animation = tween(400, easing = LinearEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "bar1"
    )
    val bar2Height by infiniteTransition.animateFloat(
        initialValue = 13f,
        targetValue = 5f,
        animationSpec = infiniteRepeatable(
            animation = tween(520, easing = LinearEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "bar2"
    )
    val bar3Height by infiniteTransition.animateFloat(
        initialValue = 6f,
        targetValue = 14f,
        animationSpec = infiniteRepeatable(
            animation = tween(380, easing = LinearEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "bar3"
    )

    Row(
        modifier = modifier.height(14.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .width(2.5.dp)
                .height(bar1Height.dp)
                .clip(RoundedCornerShape(1.dp))
                .background(barColor)
        )
        Box(
            modifier = Modifier
                .width(2.5.dp)
                .height(bar2Height.dp)
                .clip(RoundedCornerShape(1.dp))
                .background(barColor)
        )
        Box(
            modifier = Modifier
                .width(2.5.dp)
                .height(bar3Height.dp)
                .clip(RoundedCornerShape(1.dp))
                .background(barColor)
        )
    }
}

// ═══════════════════════════════════════════════════════════════════
//  HEADER BUTTON COMPONENT (CLEAN MATTE STYLE)
// ═══════════════════════════════════════════════════════════════════
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun MultiViewHeaderButton(
    icon: ImageVector,
    label: String,
    isSelected: Boolean,
    onClick: () -> Unit
) {
    var isFocused by remember { mutableStateOf(false) }

    val bgModifier = when {
        isSelected -> Modifier
            .background(UltraTokens.Accent)
            .border(1.dp, Color.White.copy(alpha = 0.3f), RoundedCornerShape(8.dp))
        isFocused -> Modifier
            .background(Color(0xFF282D3D))
            .border(1.5.dp, Color.White, RoundedCornerShape(8.dp))
        else -> Modifier
            .background(Color(0xFF141722))
            .border(1.dp, Color(0xFF262B3A), RoundedCornerShape(8.dp))
    }

    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .then(bgModifier)
            .scaleOnFocus(1.04f)
            .onFocusChanged { isFocused = it.isFocused }
            .clickable { onClick() }
            .focusable()
            .onKeyEvent {
                if (it.nativeKeyEvent.action == KeyEvent.ACTION_DOWN &&
                    (it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_DPAD_CENTER || it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_ENTER)
                ) {
                    onClick()
                    true
                } else false
            }
            .padding(horizontal = 12.dp, vertical = 7.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = if (isSelected || isFocused) Color.White else Color.White.copy(alpha = 0.7f),
                modifier = Modifier.size(15.dp)
            )
            Spacer(Modifier.width(6.dp))
            Text(
                text = label,
                color = if (isSelected || isFocused) Color.White else Color.White.copy(alpha = 0.8f),
                fontSize = 11.5.sp,
                fontWeight = if (isSelected || isFocused) FontWeight.Bold else FontWeight.Medium
            )
        }
    }
}

// ═══════════════════════════════════════════════════════════════════
//  TILE ACTION MENU MODAL (CLEAN MATTE DESIGN)
// ═══════════════════════════════════════════════════════════════════
@Composable
private fun TileActionMenuModal(
    tileIndex: Int,
    channel: TvChannel,
    isActiveAudio: Boolean,
    appLanguage: String,
    onActionChangeChannel: () -> Unit,
    onActionFullscreen: () -> Unit,
    onActionSetAudio: () -> Unit,
    onActionClear: () -> Unit,
    onDismiss: () -> Unit
) {
    val initialFocusRequester = remember { FocusRequester() }

    LaunchedEffect(Unit) {
        delay(80)
        runCatching { initialFocusRequester.requestFocus() }
    }

    BackHandler {
        onDismiss()
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.75f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { onDismiss() },
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier
                .width(420.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(Color(0xFF141722))
                .border(1.dp, Color(0xFF2C3246), RoundedCornerShape(16.dp))
                .padding(22.dp)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null
                ) {}
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                // Header with channel logo & name
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color(0xFF0C0E14))
                            .border(1.dp, Color(0xFF262B3A), RoundedCornerShape(10.dp)),
                        contentAlignment = Alignment.Center
                    ) {
                        if (!channel.logo.isNullOrEmpty()) {
                            AsyncImage(
                                model = channel.logo,
                                contentDescription = channel.name,
                                modifier = Modifier.size(32.dp),
                                contentScale = ContentScale.Fit
                            )
                        } else {
                            Icon(
                                imageVector = Icons.Rounded.LiveTv,
                                contentDescription = null,
                                tint = Color.White.copy(alpha = 0.7f),
                                modifier = Modifier.size(22.dp)
                            )
                        }
                    }

                    Spacer(Modifier.width(14.dp))

                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = channel.name,
                            color = Color.White,
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = "${Locales.getString("mv_screen", appLanguage)} ${tileIndex + 1} • ${channel.group.ifEmpty { Locales.getString("cat_general", appLanguage) }}",
                            color = UltraTokens.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                }

                Spacer(Modifier.height(4.dp))

                // Action 1: Change Channel (Initial focus)
                ActionMenuItem(
                    icon = Icons.Rounded.SwapHoriz,
                    title = Locales.getString("mv_action_change", appLanguage),
                    focusRequester = initialFocusRequester,
                    onClick = onActionChangeChannel
                )

                // Action 2: Watch Fullscreen
                ActionMenuItem(
                    icon = Icons.Rounded.Fullscreen,
                    title = Locales.getString("mv_action_fullscreen", appLanguage),
                    focusRequester = null,
                    onClick = onActionFullscreen
                )

                // Action 3: Set Audio
                if (!isActiveAudio) {
                    ActionMenuItem(
                        icon = Icons.Rounded.VolumeUp,
                        title = Locales.getString("mv_action_audio", appLanguage),
                        focusRequester = null,
                        onClick = onActionSetAudio
                    )
                }

                // Action 4: Clear Slot
                ActionMenuItem(
                    icon = Icons.Rounded.DeleteOutline,
                    title = Locales.getString("mv_action_clear", appLanguage),
                    focusRequester = null,
                    onClick = onActionClear
                )

                // Action 5: Cancel / Dismiss
                ActionMenuItem(
                    icon = Icons.Rounded.Close,
                    title = Locales.getString("mv_action_cancel", appLanguage),
                    focusRequester = null,
                    onClick = onDismiss
                )
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════════
//  ACTION MENU ITEM ROW (CLEAN MATTE STYLE)
// ═══════════════════════════════════════════════════════════════════
@Composable
private fun ActionMenuItem(
    icon: ImageVector,
    title: String,
    focusRequester: FocusRequester?,
    onClick: () -> Unit
) {
    var isFocused by remember { mutableStateOf(false) }

    val bgColor = if (isFocused) Color(0xFF282D3D) else Color(0xFF181B26)
    val borderModifier = if (isFocused) {
        Modifier.border(1.5.dp, Color.White, RoundedCornerShape(10.dp))
    } else {
        Modifier.border(1.dp, Color(0xFF262B3A), RoundedCornerShape(10.dp))
    }

    val focusMod = if (focusRequester != null) {
        Modifier.focusRequester(focusRequester)
    } else {
        Modifier
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .scaleOnFocus(1.02f)
            .clip(RoundedCornerShape(10.dp))
            .background(bgColor)
            .then(borderModifier)
            .then(focusMod)
            .onFocusChanged { isFocused = it.isFocused }
            .clickable { onClick() }
            .focusable()
            .onKeyEvent {
                if (it.nativeKeyEvent.action == KeyEvent.ACTION_DOWN &&
                    (it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_DPAD_CENTER || it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_ENTER)
                ) {
                    onClick()
                    true
                } else false
            }
            .padding(horizontal = 14.dp, vertical = 11.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(32.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(if (isFocused) UltraTokens.Accent else Color(0xFF0C0E14)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(17.dp)
                    )
                }
                Spacer(Modifier.width(12.dp))
                Text(
                    text = title,
                    color = if (isFocused) Color.White else Color.White.copy(alpha = 0.9f),
                    fontSize = 13.sp,
                    fontWeight = if (isFocused) FontWeight.Bold else FontWeight.Medium
                )
            }

            Icon(
                imageVector = Icons.Rounded.ChevronRight,
                contentDescription = null,
                tint = if (isFocused) Color.White else Color.White.copy(alpha = 0.25f),
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

// ═══════════════════════════════════════════════════════════════════
//  GROUP ➔ CHANNEL DRAWER MODAL
// ═══════════════════════════════════════════════════════════════════
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun ChannelPickerDrawerModal(
    targetTile: Int,
    allChannels: List<TvChannel>,
    allGroups: List<TvChannelGroup>,
    favoriteChannels: Set<String>,
    appLanguage: String,
    onChannelSelected: (TvChannel) -> Unit,
    onDismiss: () -> Unit
) {
    var selectedGroup by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val prefs = remember { AppPreferences(context) }

    val groupFocusRequester = remember { FocusRequester() }
    val channelFocusRequester = remember { FocusRequester() }
    val groupListState = rememberLazyListState()
    val channelListState = rememberLazyListState()

    val catFav = Locales.getString("cat_favorites", appLanguage)
    val catAll = Locales.getString("lbl_channels", appLanguage)
    val catGeneral = Locales.getString("cat_general", appLanguage)

    // Build the list of Groups with icons and counts
    val groupsList = remember(allChannels, allGroups, favoriteChannels, appLanguage) {
        val list = mutableListOf<MultiViewGroupItem>()

        // 1. Favorites Group
        val favCount = allChannels.count { favoriteChannels.contains(it.url) }
        if (favCount > 0) {
            list.add(
                MultiViewGroupItem(
                    id = "FAV",
                    name = catFav,
                    count = favCount,
                    icon = Icons.Rounded.Star
                )
            )
        }

        // 2. All Channels Group
        list.add(
            MultiViewGroupItem(
                id = "ALL",
                name = catAll,
                count = allChannels.size,
                icon = Icons.Rounded.LiveTv
            )
        )

        // 3. Dynamic Category Groups
        val distinctGroups = allChannels.map { it.group.ifEmpty { catGeneral } }.distinct()
        val serverSorted = if (allGroups.isNotEmpty()) {
            distinctGroups.sortedBy { groupName ->
                allGroups.indexOfFirst { it.name == groupName }.takeIf { it >= 0 } ?: Int.MAX_VALUE
            }
        } else {
            distinctGroups.sorted()
        }
        val sortedGroupNames = SortManager.sortGroups(serverSorted, prefs.groupSortOrder)

        for (gName in sortedGroupNames) {
            val count = allChannels.count { it.group.ifEmpty { catGeneral } == gName }
            val groupInfo = allGroups.find { it.name.equals(gName, ignoreCase = true) }
            val icon = when {
                gName.contains("sport", ignoreCase = true) -> Icons.Rounded.SportsSoccer
                gName.contains("movie", ignoreCase = true) || gName.contains("film", ignoreCase = true) || gName.contains("cinema", ignoreCase = true) -> Icons.Rounded.Movie
                gName.contains("news", ignoreCase = true) -> Icons.Rounded.Feed
                gName.contains("kid", ignoreCase = true) || gName.contains("cartoon", ignoreCase = true) -> Icons.Rounded.ChildCare
                gName.contains("music", ignoreCase = true) -> Icons.Rounded.MusicNote
                gName.contains("doc", ignoreCase = true) -> Icons.Rounded.Public
                else -> Icons.Rounded.Folder
            }

            list.add(
                MultiViewGroupItem(
                    id = gName,
                    name = gName,
                    count = count,
                    icon = icon,
                    iconUrl = groupInfo?.icon ?: ""
                )
            )
        }

        list
    }

    // Channels in the currently selected group
    val filteredChannels = remember(allChannels, selectedGroup, favoriteChannels, appLanguage) {
        val currentGroup = selectedGroup ?: return@remember emptyList<TvChannel>()
        when (currentGroup) {
            "ALL", catAll -> SortManager.sortAllChannels(allChannels, allGroups, prefs, appLanguage)
            "FAV", catFav -> {
                val favRaw = allChannels.filter { favoriteChannels.contains(it.url) }
                SortManager.sortChannelsForGroup(favRaw, catFav, prefs, appLanguage)
            }
            else -> {
                val raw = allChannels.filter { it.group.ifEmpty { catGeneral } == currentGroup }
                SortManager.sortChannelsForGroup(raw, currentGroup, prefs, appLanguage)
            }
        }
    }

    // Auto-focus on group item when drawer opens
    LaunchedEffect(selectedGroup) {
        delay(80)
        if (selectedGroup == null) {
            runCatching { groupFocusRequester.requestFocus() }
        } else {
            channelListState.scrollToItem(0)
            runCatching { channelFocusRequester.requestFocus() }
        }
    }

    // Intercept Back key to return from Channels list to Groups list
    BackHandler {
        if (selectedGroup != null) {
            selectedGroup = null
        } else {
            onDismiss()
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.75f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { onDismiss() }
    ) {
        Box(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .width(460.dp)
                .fillMaxHeight()
                .background(Color(0xFF0F121B))
                .border(
                    width = 1.dp,
                    color = Color(0xFF262B3A),
                    shape = RoundedCornerShape(topStart = 16.dp, bottomStart = 16.dp)
                )
                .clip(RoundedCornerShape(topStart = 16.dp, bottomStart = 16.dp))
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null
                ) {}
                .padding(20.dp)
        ) {
            Column(modifier = Modifier.fillMaxSize()) {
                val targetGroup = selectedGroup

                if (targetGroup == null) {
                    // ═══════════════════════════════════════════════
                    // STEP 1: SELECT CATEGORY / GROUP
                    // ═══════════════════════════════════════════════
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier
                                    .size(34.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(Color(0xFF1B1E2B)),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Category,
                                    contentDescription = null,
                                    tint = Color.White,
                                    modifier = Modifier.size(18.dp)
                                )
                            }
                            Spacer(Modifier.width(10.dp))
                            Column {
                                Text(
                                    text = "${Locales.getString("mv_select_group", appLanguage)} ${targetTile + 1}",
                                    color = Color.White,
                                    fontSize = 14.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                                Text(
                                    text = "${groupsList.size} ${Locales.getString("lbl_groups", appLanguage).lowercase()}",
                                    color = UltraTokens.TextSecondary,
                                    fontSize = 11.sp
                                )
                            }
                        }

                        // Close Button
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .background(Color(0xFF1B1E2B))
                                .clickable { onDismiss() }
                                .focusable(),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = "Close",
                                tint = Color.White,
                                modifier = Modifier.size(16.dp)
                            )
                        }
                    }

                    Spacer(Modifier.height(14.dp))

                    // Groups Vertical List
                    LazyColumn(
                        state = groupListState,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                    ) {
                        itemsIndexed(groupsList) { index, gItem ->
                            val isFirstItem = (index == 0)
                            GroupPickerCard(
                                groupItem = gItem,
                                appLanguage = appLanguage,
                                focusRequester = if (isFirstItem) groupFocusRequester else null,
                                onClick = { selectedGroup = gItem.id }
                            )
                        }
                    }
                } else {
                    // ═══════════════════════════════════════════════
                    // STEP 2: SELECT CHANNEL IN THE GROUP
                    // ═══════════════════════════════════════════════
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier.weight(1f)
                        ) {
                            // Back Button to Groups
                            Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .background(Color(0xFF1B1E2B))
                                    .clickable { selectedGroup = null }
                                    .focusable(),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.ArrowBack,
                                    contentDescription = "Back to Groups",
                                    tint = Color.White,
                                    modifier = Modifier.size(16.dp)
                                )
                            }

                            Spacer(Modifier.width(10.dp))

                            Column {
                                Text(
                                    text = targetGroup,
                                    color = Color.White,
                                    fontSize = 15.sp,
                                    fontWeight = FontWeight.Bold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    text = "${filteredChannels.size} ${Locales.getString("lbl_channels", appLanguage).lowercase()}",
                                    color = UltraTokens.TextSecondary,
                                    fontSize = 11.sp
                                )
                            }
                        }

                        // Close Button
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .background(Color(0xFF1B1E2B))
                                .clickable { onDismiss() }
                                .focusable(),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = "Close",
                                tint = Color.White,
                                modifier = Modifier.size(16.dp)
                            )
                        }
                    }

                    Spacer(Modifier.height(14.dp))

                    // Channels Vertical List
                    LazyColumn(
                        state = channelListState,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                    ) {
                        itemsIndexed(filteredChannels) { index, ch ->
                            val isFirstItem = (index == 0)
                            ChannelPickerCard(
                                channel = ch,
                                index = index + 1,
                                focusRequester = if (isFirstItem) channelFocusRequester else null,
                                onClick = { onChannelSelected(ch) }
                            )
                        }
                    }
                }
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════════
//  GROUP PICKER CARD ITEM (CLEAN MATTE STYLE)
// ═══════════════════════════════════════════════════════════════════
@Composable
private fun GroupPickerCard(
    groupItem: MultiViewGroupItem,
    appLanguage: String,
    focusRequester: FocusRequester?,
    onClick: () -> Unit
) {
    var isFocused by remember { mutableStateOf(false) }

    val bgColor = if (isFocused) Color(0xFF282D3D) else Color(0xFF151822)
    val borderModifier = if (isFocused) {
        Modifier.border(1.5.dp, Color.White, RoundedCornerShape(10.dp))
    } else {
        Modifier.border(1.dp, Color(0xFF242837), RoundedCornerShape(10.dp))
    }

    val focusMod = if (focusRequester != null) {
        Modifier.focusRequester(focusRequester)
    } else {
        Modifier
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .scaleOnFocus(1.02f)
            .clip(RoundedCornerShape(10.dp))
            .background(bgColor)
            .then(borderModifier)
            .then(focusMod)
            .onFocusChanged { isFocused = it.isFocused }
            .clickable { onClick() }
            .focusable()
            .onKeyEvent {
                if (it.nativeKeyEvent.action == KeyEvent.ACTION_DOWN &&
                    (it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_DPAD_CENTER || it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_ENTER)
                ) {
                    onClick()
                    true
                } else false
            }
            .padding(horizontal = 14.dp, vertical = 11.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.weight(1f)
            ) {
                // Group Icon Box
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color(0xFF0C0E14))
                        .border(1.dp, Color(0xFF222635), RoundedCornerShape(8.dp)),
                    contentAlignment = Alignment.Center
                ) {
                    if (groupItem.iconUrl.isNotEmpty()) {
                        AsyncImage(
                            model = groupItem.iconUrl,
                            contentDescription = null,
                            modifier = Modifier.size(22.dp)
                        )
                    } else {
                        Icon(
                            imageVector = groupItem.icon,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }

                Spacer(Modifier.width(12.dp))

                Column {
                    Text(
                        text = groupItem.name,
                        color = Color.White,
                        fontSize = 13.5.sp,
                        fontWeight = if (isFocused) FontWeight.Bold else FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = "${groupItem.count} ${Locales.getString("lbl_channels", appLanguage).lowercase()}",
                        color = UltraTokens.TextSecondary,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
            }

            // Arrow Chevron
            Icon(
                imageVector = Icons.Rounded.ChevronRight,
                contentDescription = null,
                tint = if (isFocused) Color.White else Color.White.copy(alpha = 0.3f),
                modifier = Modifier.size(20.dp)
            )
        }
    }
}

// ═══════════════════════════════════════════════════════════════════
//  CHANNEL PICKER CARD ITEM (CLEAN MATTE STYLE)
// ═══════════════════════════════════════════════════════════════════
@Composable
private fun ChannelPickerCard(
    channel: TvChannel,
    index: Int,
    focusRequester: FocusRequester?,
    onClick: () -> Unit
) {
    var isFocused by remember { mutableStateOf(false) }

    val bgColor = if (isFocused) Color(0xFF282D3D) else Color(0xFF151822)
    val borderModifier = if (isFocused) {
        Modifier.border(1.5.dp, Color.White, RoundedCornerShape(10.dp))
    } else {
        Modifier.border(1.dp, Color(0xFF242837), RoundedCornerShape(10.dp))
    }

    val focusMod = if (focusRequester != null) {
        Modifier.focusRequester(focusRequester)
    } else {
        Modifier
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .scaleOnFocus(1.02f)
            .clip(RoundedCornerShape(10.dp))
            .background(bgColor)
            .then(borderModifier)
            .then(focusMod)
            .onFocusChanged { isFocused = it.isFocused }
            .clickable { onClick() }
            .focusable()
            .onKeyEvent {
                if (it.nativeKeyEvent.action == KeyEvent.ACTION_DOWN &&
                    (it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_DPAD_CENTER || it.nativeKeyEvent.keyCode == KeyEvent.KEYCODE_ENTER)
                ) {
                    onClick()
                    true
                } else false
            }
            .padding(horizontal = 12.dp, vertical = 9.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            // Index Pill
            Box(
                modifier = Modifier
                    .size(24.dp)
                    .clip(RoundedCornerShape(6.dp))
                    .background(if (isFocused) UltraTokens.Accent else Color(0xFF0C0E14)),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "$index",
                    color = Color.White,
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.Bold
                )
            }

            Spacer(Modifier.width(10.dp))

            // Channel Logo Thumbnail
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(Color(0xFF0C0E14)),
                contentAlignment = Alignment.Center
            ) {
                if (!channel.logo.isNullOrEmpty()) {
                    AsyncImage(
                        model = channel.logo,
                        contentDescription = channel.name,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.size(28.dp)
                    )
                } else {
                    Icon(
                        imageVector = Icons.Rounded.Tv,
                        contentDescription = null,
                        tint = Color.White.copy(alpha = 0.4f),
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            Spacer(Modifier.width(12.dp))

            // Channel Details
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = channel.name,
                    color = if (isFocused) Color.White else Color.White.copy(alpha = 0.9f),
                    fontSize = 13.sp,
                    fontWeight = if (isFocused) FontWeight.Bold else FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (channel.group.isNotEmpty()) {
                    Text(
                        text = channel.group,
                        color = UltraTokens.TextSecondary,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Normal,
                        maxLines = 1
                    )
                }
            }

            if (isFocused) {
                Icon(
                    imageVector = Icons.Rounded.AddCircle,
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(20.dp)
                )
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════════
//  MULTI-VIEW PLAYER TILE (CLEAN MATTE DESIGN)
// ═══════════════════════════════════════════════════════════════════
@OptIn(UnstableApi::class)
@Composable
private fun MultiViewPlayerTile(
    tileIndex: Int,
    channel: TvChannel?,
    isActiveAudio: Boolean,
    isDrawerOpen: Boolean,
    focusRequester: FocusRequester,
    appLanguage: String,
    onFocused: () -> Unit,
    onTileClicked: () -> Unit,
    onExpandFullscreen: () -> Unit,
    onClearSlot: () -> Unit
) {
    val context = LocalContext.current
    var isBuffering by remember { mutableStateOf(false) }
    var hasError by remember { mutableStateOf(false) }
    var retryTrigger by remember { mutableIntStateOf(0) }
    var isFocused by remember { mutableStateOf(false) }

    // Dedicated ExoPlayer for this tile slot
    val exoPlayer = remember {
        val renderersFactory = DefaultRenderersFactory(context).apply {
            setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER)
            setEnableDecoderFallback(true)
        }

        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                1_500,  // minBufferMs
                4_000,  // maxBufferMs
                500,    // bufferForPlaybackMs
                1_000   // bufferForPlaybackAfterRebufferMs
            )
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()

        ExoPlayer.Builder(context, renderersFactory)
            .setLoadControl(loadControl)
            .build().apply {
                playWhenReady = true
                repeatMode = androidx.media3.common.Player.REPEAT_MODE_OFF
                videoScalingMode = C.VIDEO_SCALING_MODE_SCALE_TO_FIT
            }
    }

    // Dynamic Volume Management: Active tile plays audio (1.0), all other tiles are silent (0.0)
    LaunchedEffect(isActiveAudio) {
        exoPlayer.volume = if (isActiveAudio) 1.0f else 0.0f
    }

    // Resolve & Load Stream
    LaunchedEffect(channel?.url, retryTrigger) {
        if (channel != null && channel.url.isNotEmpty()) {
            isBuffering = true
            hasError = false
            exoPlayer.stop()
            exoPlayer.clearMediaItems()

            var finalUrl = channel.url
            var drmScheme = channel.drmScheme ?: ""
            var drmLicense = channel.drmLicense ?: ""

            // Parse embedded DRM parameters
            if (finalUrl.contains("|drmScheme=")) {
                val parts = finalUrl.split("|")
                finalUrl = parts[0]
                val params = parts.getOrNull(1)?.split("&") ?: emptyList()
                for (param in params) {
                    if (param.startsWith("drmScheme=")) {
                        drmScheme = param.substringAfter("drmScheme=")
                    } else if (param.startsWith("drmLicense=")) {
                        drmLicense = param.substringAfter("drmLicense=")
                    }
                }
            }

            val userAgent = if (!channel.userAgent.isNullOrEmpty()) channel.userAgent else "SmartIPTV"

            // Resolve dynamic/redirected URLs
            finalUrl = withContext(Dispatchers.IO) {
                // Bundled MyTV links carry a session token the stream hosts
                // reject once it is stale — swap in a fresh one first.
                val withFreshToken = com.kobani4k.player.MyTvLinks.resolve(finalUrl)
                StreamResolver.resolveIfNeeded(withFreshToken, userAgent)
            }

            val streamUri = Uri.parse(finalUrl)
            val builder = MediaItem.Builder().setUri(streamUri)

            if (finalUrl.contains("m3u8", ignoreCase = true)) {
                builder.setMimeType(MimeTypes.APPLICATION_M3U8)
            } else if (finalUrl.contains("mpd", ignoreCase = true)) {
                builder.setMimeType(MimeTypes.APPLICATION_MPD)
            }

            var customDrmSessionManager: DefaultDrmSessionManager? = null

            if (drmScheme.isNotEmpty() && drmLicense.isNotEmpty()) {
                val isClearKey = drmScheme.equals("clearkey", ignoreCase = true) ||
                        drmScheme.equals("clear_key", ignoreCase = true)

                if (isClearKey && drmLicense.contains(":") && !drmLicense.startsWith("http")) {
                    try {
                        val keyPairs = drmLicense.split(",")
                        val jsonKeys = keyPairs.map { pair ->
                            val parts = pair.split(":")
                            if (parts.size == 2) {
                                val kidHex = parts[0].trim()
                                val keyHex = parts[1].trim()
                                val kidBytes = kidHex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
                                val keyBytes = keyHex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
                                val kidB64 = android.util.Base64.encodeToString(kidBytes, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP)
                                val keyB64 = android.util.Base64.encodeToString(keyBytes, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP)
                                "{\"kty\":\"oct\",\"k\":\"${keyB64}\",\"kid\":\"${kidB64}\"}"
                            } else ""
                        }.filter { it.isNotEmpty() }.joinToString(",")

                        val json = "{\"keys\":[$jsonKeys],\"type\":\"temporary\"}"
                        val drmCallback = LocalMediaDrmCallback(json.toByteArray())
                        customDrmSessionManager = DefaultDrmSessionManager.Builder()
                            .setUuidAndExoMediaDrmProvider(C.CLEARKEY_UUID, FrameworkMediaDrm.DEFAULT_PROVIDER)
                            .setMultiSession(false)
                            .build(drmCallback)
                    } catch (_: Exception) {}
                }

                if (customDrmSessionManager == null) {
                    val schemeUuid = when (drmScheme.lowercase()) {
                        "widevine" -> C.WIDEVINE_UUID
                        "playready" -> C.PLAYREADY_UUID
                        else -> C.CLEARKEY_UUID
                    }
                    val drmConfig = MediaItem.DrmConfiguration.Builder(schemeUuid)
                        .setLicenseUri(drmLicense)
                        .setForceDefaultLicenseUri(true)
                        .build()
                    builder.setDrmConfiguration(drmConfig)
                }
            }

            val dynamicHttpFactory = DefaultHttpDataSource.Factory()
                .setUserAgent(userAgent)
                .setAllowCrossProtocolRedirects(true)
                .setConnectTimeoutMs(8_000)
                .setReadTimeoutMs(10_000)

            val requestProps = mutableMapOf<String, String>()
            requestProps["X-Optic-Security-Token"] = "k4k-secure-stream-99X"
            if (!channel.referer.isNullOrEmpty()) {
                requestProps["Referer"] = channel.referer
            }
            dynamicHttpFactory.setDefaultRequestProperties(requestProps)

            val mediaSourceFactory = DefaultMediaSourceFactory(context)
                .setDataSourceFactory(dynamicHttpFactory)

            if (customDrmSessionManager != null) {
                mediaSourceFactory.setDrmSessionManagerProvider { customDrmSessionManager }
            }

            val mediaSource = mediaSourceFactory.createMediaSource(builder.build())
            exoPlayer.setMediaSource(mediaSource)
            exoPlayer.prepare()
        } else {
            exoPlayer.stop()
            exoPlayer.clearMediaItems()
            isBuffering = false
            hasError = false
        }
    }

    DisposableEffect(Unit) {
        val listener = object : androidx.media3.common.Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                isBuffering = (state == androidx.media3.common.Player.STATE_BUFFERING)
            }

            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                isBuffering = false
                hasError = true
            }
        }
        exoPlayer.addListener(listener)
        onDispose {
            exoPlayer.removeListener(listener)
            exoPlayer.release()
        }
    }

    // Clean, sharp borders — no glow
    val borderModifier = when {
        isFocused -> Modifier.border(2.dp, Color.White, RoundedCornerShape(12.dp))
        isActiveAudio -> Modifier.border(1.5.dp, UltraTokens.Accent, RoundedCornerShape(12.dp))
        else -> Modifier.border(1.dp, Color(0xFF262A38), RoundedCornerShape(12.dp))
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .clip(RoundedCornerShape(12.dp))
            .background(Color(0xFF0C0E14))
            .then(borderModifier)
            .focusRequester(focusRequester)
            .focusProperties {
                canFocus = !isDrawerOpen
            }
            .onFocusChanged {
                isFocused = it.isFocused
                if (it.isFocused) {
                    onFocused()
                }
            }
            .focusable(!isDrawerOpen)
            .clickable {
                onFocused()
                onTileClicked()
            }
            .onKeyEvent { keyEvent ->
                if (keyEvent.nativeKeyEvent.action == KeyEvent.ACTION_DOWN) {
                    when (keyEvent.nativeKeyEvent.keyCode) {
                        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                            onTileClicked()
                            true
                        }
                        KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_BUTTON_Y, KeyEvent.KEYCODE_F -> {
                            onExpandFullscreen()
                            true
                        }
                        KeyEvent.KEYCODE_DEL, KeyEvent.KEYCODE_FORWARD_DEL, KeyEvent.KEYCODE_BUTTON_X -> {
                            onClearSlot()
                            true
                        }
                        else -> false
                    }
                } else false
            }
    ) {
        // Video View
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    player = exoPlayer
                    useController = false
                    keepScreenOn = true
                    resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                }
            },
            update = { playerView ->
                if (playerView.player != exoPlayer) {
                    playerView.player = exoPlayer
                }
                playerView.resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                playerView.requestLayout()
            },
            modifier = Modifier.fillMaxSize()
        )

        // Buffering Indicator
        if (isBuffering && channel != null) {
            Box(
                modifier = Modifier.fillMaxSize(),
                contentAlignment = Alignment.Center
            ) {
                CircularProgressIndicator(
                    color = Color.White,
                    modifier = Modifier.size(34.dp),
                    strokeWidth = 2.5.dp
                )
            }
        }

        // Stream Error Overlay
        if (hasError && channel != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xFF0C0E14).copy(alpha = 0.85f)),
                contentAlignment = Alignment.Center
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(
                        imageVector = Icons.Rounded.ErrorOutline,
                        contentDescription = null,
                        tint = Color(0xFFFF5252),
                        modifier = Modifier.size(30.dp)
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = Locales.getString("msg_network_error", appLanguage),
                        color = Color.White,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    Spacer(Modifier.height(8.dp))
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color(0xFF282D3D))
                            .border(1.dp, Color.White.copy(alpha = 0.2f), RoundedCornerShape(6.dp))
                            .clickable { retryTrigger++ }
                            .padding(horizontal = 12.dp, vertical = 4.dp)
                    ) {
                        Text(
                            text = Locales.getString("btn_try_again", appLanguage),
                            color = Color.White,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }
            }
        }

        // Empty Channel State (Prompt to Add Channel)
        if (channel == null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xFF10131C)),
                contentAlignment = Alignment.Center
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center
                ) {
                    Box(
                        modifier = Modifier
                            .size(50.dp)
                            .clip(CircleShape)
                            .background(if (isFocused) Color(0xFF282D3D) else Color(0xFF181B26))
                            .border(
                                1.dp,
                                if (isFocused) Color.White else Color(0xFF2E3448),
                                CircleShape
                            ),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Add,
                            contentDescription = null,
                            tint = if (isFocused) Color.White else Color.White.copy(alpha = 0.5f),
                            modifier = Modifier.size(28.dp)
                        )
                    }
                    Spacer(Modifier.height(10.dp))
                    Text(
                        text = "${Locales.getString("mv_screen", appLanguage)} ${tileIndex + 1}",
                        color = if (isFocused) Color.White else Color.White.copy(alpha = 0.8f),
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Spacer(Modifier.height(3.dp))
                    Text(
                        text = Locales.getString("mv_empty_slot", appLanguage),
                        color = Color.White.copy(alpha = 0.45f),
                        fontSize = 11.sp
                    )
                }
            }
        }

        // Top Status Header (Screen Label & Clean Audio Equalizer)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(8.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (channel != null) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color(0xFF0C0E14).copy(alpha = 0.85f))
                        .border(1.dp, Color(0xFF262B3A), RoundedCornerShape(6.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (!channel.logo.isNullOrEmpty()) {
                        AsyncImage(
                            model = channel.logo,
                            contentDescription = null,
                            modifier = Modifier.size(15.dp).clip(RoundedCornerShape(2.dp))
                        )
                        Spacer(Modifier.width(6.dp))
                    }
                    Text(
                        text = "${tileIndex + 1}. ${channel.name}",
                        color = Color.White,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            } else {
                Spacer(Modifier.width(1.dp))
            }

            // Audio Status Pill
            if (isActiveAudio) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .background(UltraTokens.Accent)
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    CleanAudioWave(barColor = Color.White)
                    Spacer(Modifier.width(5.dp))
                    Text(
                        text = Locales.getString("mv_audio_on", appLanguage),
                        color = Color.White,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = 0.5.sp
                    )
                }
            } else if (channel != null) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color(0xFF0C0E14).copy(alpha = 0.75f))
                        .border(1.dp, Color(0xFF262B3A), RoundedCornerShape(6.dp))
                        .padding(horizontal = 6.dp, vertical = 3.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Rounded.VolumeOff,
                        contentDescription = null,
                        tint = Color.White.copy(alpha = 0.4f),
                        modifier = Modifier.size(12.dp)
                    )
                }
            }
        }

        // Bottom Action Hints (Visible when Focused on Channel)
        if (isFocused && channel != null) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .align(Alignment.BottomCenter)
                    .background(Color(0xFF0C0E14).copy(alpha = 0.9f))
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                contentAlignment = Alignment.Center
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "• [OK] ${Locales.getString("mv_action_title", appLanguage)}",
                        color = Color.White,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = "• [Play] ${Locales.getString("mv_fullscreen", appLanguage)}",
                        color = Color.White.copy(alpha = 0.7f),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
            }
        }
    }
}
