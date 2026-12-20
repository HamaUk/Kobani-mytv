package com.kobani4k.app.tv.ui

import android.view.KeyEvent
import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import com.kobani4k.app.tv.data.TvChannel
import com.kobani4k.app.tv.ui.theme.UltraTokens

enum class SortMode { NONE, GROUPS, CHANNELS }

// ═══════════════════════════════════════════════════════════════
//  SORT OVERLAY — full-screen dim + side panel
// ═══════════════════════════════════════════════════════════════

@Composable
fun SortOverlay(
    mode: SortMode,
    // For group sort
    groups: List<String>,
    onGroupsReordered: (List<String>) -> Unit,
    // For channel sort
    currentGroup: String,
    channels: List<TvChannel>,
    onChannelsReordered: (List<TvChannel>) -> Unit,
    // Dismiss
    onDismiss: () -> Unit
) {
    if (mode == SortMode.NONE) return

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.72f))
    ) {
        AnimatedVisibility(
            visible = true,
            enter = slideInHorizontally { -it } + fadeIn(tween(200)),
            exit = slideOutHorizontally { -it } + fadeOut(tween(200)),
            modifier = Modifier.align(Alignment.CenterStart)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxHeight()
                    .width(440.dp)
                    .background(
                        Brush.horizontalGradient(
                            listOf(UltraTokens.Surface, UltraTokens.Surface.copy(alpha = 0.92f))
                        )
                    )
                    .border(
                        width = 1.dp,
                        color = UltraTokens.Divider,
                        shape = RoundedCornerShape(topEnd = 16.dp, bottomEnd = 16.dp)
                    )
            ) {
                when (mode) {
                    SortMode.GROUPS -> GroupSortPanel(
                        groups = groups,
                        onSave = { onGroupsReordered(it); onDismiss() },
                        onCancel = onDismiss
                    )
                    SortMode.CHANNELS -> ChannelSortPanel(
                        groupName = currentGroup,
                        channels = channels,
                        onSave = { onChannelsReordered(it); onDismiss() },
                        onCancel = onDismiss
                    )
                    else -> {}
                }
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════
//  GROUP SORT PANEL
// ═══════════════════════════════════════════════════════════════

@Composable
fun GroupSortPanel(
    groups: List<String>,
    onSave: (List<String>) -> Unit,
    onCancel: () -> Unit
) {
    var items by remember { mutableStateOf(groups.toMutableList()) }
    var pickedIndex by remember { mutableStateOf<Int?>(null) }
    val listState = rememberLazyListState()
    val firstFocusRequester = remember { FocusRequester() }

    LaunchedEffect(Unit) {
        runCatching { firstFocusRequester.requestFocus() }
    }

    Column(modifier = Modifier.fillMaxSize().padding(24.dp)) {
        // Header
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier.fillMaxWidth()
        ) {
            Column {
                Text(
                    "Sort Groups",
                    color = Color.White,
                    fontSize = 22.sp,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    "Pick a group, then move it with ↑↓",
                    color = UltraTokens.TextSecondary,
                    fontSize = 13.sp
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SortActionBtn("Cancel", Icons.Rounded.Close, Color.White.copy(0.15f)) { onCancel() }
                SortActionBtn("Save", Icons.Rounded.Check, UltraTokens.Accent.copy(0.8f)) {
                    onSave(items.toList())
                }
            }
        }

        Spacer(Modifier.height(4.dp))
        Box(Modifier.fillMaxWidth().height(1.dp).background(UltraTokens.Divider))
        Spacer(Modifier.height(16.dp))

        LazyColumn(state = listState, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            itemsIndexed(items, key = { _, g -> g }) { index, group ->
                val isPicked = pickedIndex == index
                var isFocused by remember { mutableStateOf(false) }
                val scale by animateFloatAsState(
                    targetValue = if (isPicked) 1.03f else 1f,
                    animationSpec = tween(100),
                    label = "scale"
                )

                val fr = if (index == 0) firstFocusRequester else remember { FocusRequester() }

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .scale(scale)
                        .clip(RoundedCornerShape(10.dp))
                        .background(
                            when {
                                isPicked  -> UltraTokens.Accent.copy(alpha = 0.25f)
                                isFocused -> Color.White.copy(alpha = 0.10f)
                                else      -> UltraTokens.Background.copy(alpha = 0.6f)
                            }
                        )
                        .border(
                            width = if (isPicked || isFocused) 1.5.dp else 1.dp,
                            color = when {
                                isPicked  -> UltraTokens.Accent
                                isFocused -> Color.White.copy(0.4f)
                                else      -> UltraTokens.Divider
                            },
                            shape = RoundedCornerShape(10.dp)
                        )
                        .focusRequester(fr)
                        .onFocusChanged { isFocused = it.isFocused }
                        .focusable()
                        .onKeyEvent { keyEvent ->
                            if (keyEvent.nativeKeyEvent.action != KeyEvent.ACTION_DOWN) return@onKeyEvent false
                            when (keyEvent.nativeKeyEvent.keyCode) {
                                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                                    // Toggle pick/drop
                                    pickedIndex = if (isPicked) null else index
                                    true
                                }
                                KeyEvent.KEYCODE_DPAD_UP -> {
                                    if (isPicked && index > 0) {
                                        val tmp = items.toMutableList()
                                        val moved = tmp.removeAt(index)
                                        tmp.add(index - 1, moved)
                                        items = tmp
                                        pickedIndex = index - 1
                                    }
                                    isPicked
                                }
                                KeyEvent.KEYCODE_DPAD_DOWN -> {
                                    if (isPicked && index < items.size - 1) {
                                        val tmp = items.toMutableList()
                                        val moved = tmp.removeAt(index)
                                        tmp.add(index + 1, moved)
                                        items = tmp
                                        pickedIndex = index + 1
                                    }
                                    isPicked
                                }
                                KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE -> {
                                    if (isPicked) { pickedIndex = null; true } else false
                                }
                                else -> false
                            }
                        }
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Icon(
                        if (isPicked) Icons.Rounded.DragHandle else Icons.Rounded.Reorder,
                        contentDescription = null,
                        tint = if (isPicked) UltraTokens.Accent else UltraTokens.TextSecondary,
                        modifier = Modifier.size(20.dp)
                    )
                    Text(
                        group,
                        color = if (isPicked) Color.White else UltraTokens.Text,
                        fontSize = 15.sp,
                        fontWeight = if (isPicked) FontWeight.Bold else FontWeight.Normal,
                        modifier = Modifier.weight(1f)
                    )
                    if (isPicked) {
                        Icon(
                            Icons.Rounded.UnfoldMore,
                            contentDescription = "Moving",
                            tint = UltraTokens.Accent,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }
        }

        Spacer(Modifier.weight(1f))
        Text(
            "Press OK to pick • ↑↓ to move • OK to drop • Back to cancel",
            color = UltraTokens.TextSecondary,
            fontSize = 11.sp,
            modifier = Modifier.padding(top = 12.dp)
        )
    }
}

// ═══════════════════════════════════════════════════════════════
//  CHANNEL SORT PANEL
// ═══════════════════════════════════════════════════════════════

@Composable
fun ChannelSortPanel(
    groupName: String,
    channels: List<TvChannel>,
    onSave: (List<TvChannel>) -> Unit,
    onCancel: () -> Unit
) {
    var items by remember { mutableStateOf(channels.toMutableList()) }
    var pickedIndex by remember { mutableStateOf<Int?>(null) }
    val listState = rememberLazyListState()
    val firstFocusRequester = remember { FocusRequester() }

    LaunchedEffect(Unit) {
        runCatching { firstFocusRequester.requestFocus() }
    }

    Column(modifier = Modifier.fillMaxSize().padding(24.dp)) {
        // Header
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier.fillMaxWidth()
        ) {
            Column {
                Text(
                    "Sort Channels",
                    color = Color.White,
                    fontSize = 22.sp,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    groupName,
                    color = UltraTokens.Accent,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SortActionBtn("Cancel", Icons.Rounded.Close, Color.White.copy(0.15f)) { onCancel() }
                SortActionBtn("Save", Icons.Rounded.Check, UltraTokens.Accent.copy(0.8f)) {
                    onSave(items.toList())
                }
            }
        }

        Spacer(Modifier.height(4.dp))
        Box(Modifier.fillMaxWidth().height(1.dp).background(UltraTokens.Divider))
        Spacer(Modifier.height(16.dp))

        LazyColumn(state = listState, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            itemsIndexed(items, key = { _, ch -> ch.url }) { index, channel ->
                val isPicked = pickedIndex == index
                var isFocused by remember { mutableStateOf(false) }
                val scale by animateFloatAsState(
                    targetValue = if (isPicked) 1.02f else 1f,
                    animationSpec = tween(100),
                    label = "scale"
                )

                val fr = if (index == 0) firstFocusRequester else remember { FocusRequester() }

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .scale(scale)
                        .clip(RoundedCornerShape(9.dp))
                        .background(
                            when {
                                isPicked  -> UltraTokens.Accent.copy(alpha = 0.2f)
                                isFocused -> Color.White.copy(alpha = 0.08f)
                                else      -> UltraTokens.Background.copy(alpha = 0.5f)
                            }
                        )
                        .border(
                            width = if (isPicked || isFocused) 1.5.dp else 0.8.dp,
                            color = when {
                                isPicked  -> UltraTokens.Accent
                                isFocused -> Color.White.copy(0.35f)
                                else      -> UltraTokens.Divider.copy(0.5f)
                            },
                            shape = RoundedCornerShape(9.dp)
                        )
                        .focusRequester(fr)
                        .onFocusChanged { isFocused = it.isFocused }
                        .focusable()
                        .onKeyEvent { keyEvent ->
                            if (keyEvent.nativeKeyEvent.action != KeyEvent.ACTION_DOWN) return@onKeyEvent false
                            when (keyEvent.nativeKeyEvent.keyCode) {
                                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                                    pickedIndex = if (isPicked) null else index
                                    true
                                }
                                KeyEvent.KEYCODE_DPAD_UP -> {
                                    if (isPicked && index > 0) {
                                        val tmp = items.toMutableList()
                                        val moved = tmp.removeAt(index)
                                        tmp.add(index - 1, moved)
                                        items = tmp
                                        pickedIndex = index - 1
                                    }
                                    isPicked
                                }
                                KeyEvent.KEYCODE_DPAD_DOWN -> {
                                    if (isPicked && index < items.size - 1) {
                                        val tmp = items.toMutableList()
                                        val moved = tmp.removeAt(index)
                                        tmp.add(index + 1, moved)
                                        items = tmp
                                        pickedIndex = index + 1
                                    }
                                    isPicked
                                }
                                KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE -> {
                                    if (isPicked) { pickedIndex = null; true } else false
                                }
                                else -> false
                            }
                        }
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    // Position number
                    Text(
                        "${index + 1}",
                        color = UltraTokens.TextSecondary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.width(24.dp)
                    )
                    Icon(
                        if (isPicked) Icons.Rounded.DragHandle else Icons.Rounded.Reorder,
                        contentDescription = null,
                        tint = if (isPicked) UltraTokens.Accent else UltraTokens.TextSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        channel.name,
                        color = if (isPicked) Color.White else UltraTokens.Text,
                        fontSize = 14.sp,
                        fontWeight = if (isPicked) FontWeight.SemiBold else FontWeight.Normal,
                        modifier = Modifier.weight(1f),
                        maxLines = 1,
                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis
                    )
                    if (isPicked) {
                        Icon(
                            Icons.Rounded.UnfoldMore,
                            contentDescription = null,
                            tint = UltraTokens.Accent,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
            }
        }

        Spacer(Modifier.weight(1f))
        Text(
            "Press OK to pick • ↑↓ to move • OK to drop • Back to cancel",
            color = UltraTokens.TextSecondary,
            fontSize = 11.sp,
            modifier = Modifier.padding(top = 12.dp)
        )
    }
}

// ═══════════════════════════════════════════════════════════════
//  SHARED HELPER
// ═══════════════════════════════════════════════════════════════

@Composable
private fun SortActionBtn(
    label: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    bg: Color,
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .background(if (focused) bg.copy(alpha = (bg.alpha + 0.15f).coerceAtMost(1f)) else bg)
            .border(1.dp, if (focused) Color.White.copy(0.5f) else Color.Transparent, RoundedCornerShape(8.dp))
            .onFocusChanged { focused = it.isFocused }
            .focusable()
            .clickable { onClick() }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
        Text(label, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
    }
}
