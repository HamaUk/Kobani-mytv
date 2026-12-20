package com.kobani4k.app.tv.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.rounded.Movie
import androidx.compose.material3.Icon
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import com.kobani4k.app.tv.data.TmdbMovie
import com.kobani4k.app.tv.data.TmdbService
import com.kobani4k.app.tv.data.TvChannel
import com.kobani4k.app.tv.ui.theme.UltraTokens
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun MoviesGridScreen(
    channels: List<TvChannel>,
    onMovieClick: (TvChannel) -> Unit
) {
    val context = LocalContext.current
    val tmdbService = remember { TmdbService().init(context) }
    
    val groupedChannels = remember(channels) {
        channels.groupBy { if (it.group.isBlank()) "All Movies" else it.group }
    }

    var selectedCategory by remember { mutableStateOf<String?>(null) } // null means "All Movies"

    var focusedChannel by remember { mutableStateOf<TvChannel?>(channels.firstOrNull()) }
    var focusedTmdbMovie by remember { mutableStateOf<TmdbMovie?>(null) }
    
    // Debounced TMDB hero fetch to prevent excessive calls during rapid navigation
    LaunchedEffect(focusedChannel) {
        focusedChannel?.let { channel ->
            delay(120)
            focusedTmdbMovie = tmdbService.findMovie(channel.name)
        }
    }

    val gridState = rememberLazyGridState()

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(UltraTokens.Background)
    ) {
        // Hero Section Background Backdrop + Metadata Preview
        MovieHeroPreviewSection(
            channel = focusedChannel,
            tmdbMovie = focusedTmdbMovie
        )

        // 5-Column Grid: exactly 5 movies each line, wrapping down
        LazyVerticalGrid(
            columns = GridCells.Fixed(5),
            state = gridState,
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 32.dp, end = 32.dp, top = 230.dp, bottom = 64.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // Category selector chips (spans all 5 columns)
            if (groupedChannels.size > 1) {
                item(key = "category_selector", span = { GridItemSpan(5) }) {
                    LazyRow(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        contentPadding = PaddingValues(vertical = 4.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        item {
                            CategoryChip(
                                title = "All Movies",
                                count = channels.size,
                                isSelected = selectedCategory == null,
                                onClick = { selectedCategory = null }
                            )
                        }
                        items(groupedChannels.keys.toList()) { group ->
                            CategoryChip(
                                title = group,
                                count = groupedChannels[group]?.size ?: 0,
                                isSelected = selectedCategory == group,
                                onClick = { selectedCategory = group }
                            )
                        }
                    }
                }
            }

            if (selectedCategory != null) {
                // Show selected category in lines of 5
                val categoryChannels = groupedChannels[selectedCategory] ?: emptyList()
                items(
                    items = categoryChannels,
                    key = { "${selectedCategory}_${it.name}_${it.url}" }
                ) { channel ->
                    MoviePosterCard(
                        channel = channel,
                        tmdbService = tmdbService,
                        onFocus = { focusedChannel = channel },
                        onClick = { onMovieClick(channel) }
                    )
                }
            } else {
                // Show all categories, each formatted in lines of 5
                groupedChannels.forEach { (groupName, groupChannels) ->
                    if (groupedChannels.size > 1) {
                        item(
                            key = "header_$groupName",
                            span = { GridItemSpan(5) }
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(top = 10.dp, bottom = 2.dp)
                            ) {
                                Text(
                                    text = groupName,
                                    fontSize = 18.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = UltraTokens.Text
                                )
                                Spacer(Modifier.width(8.dp))
                                Box(
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(Color.White.copy(alpha = 0.1f))
                                        .padding(horizontal = 7.dp, vertical = 2.dp)
                                ) {
                                    Text(
                                        text = "${groupChannels.size}",
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = UltraTokens.TextSecondary
                                    )
                                }
                            }
                        }
                    }

                    items(
                        items = groupChannels,
                        key = { "${groupName}_${it.name}_${it.url}" }
                    ) { channel ->
                        MoviePosterCard(
                            channel = channel,
                            tmdbService = tmdbService,
                            onFocus = { focusedChannel = channel },
                            onClick = { onMovieClick(channel) }
                        )
                    }
                }
            }
        }
        
        // Top Gradient Scrim for Status Bar area
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(60.dp)
                .background(
                    brush = Brush.verticalGradient(
                        colors = listOf(UltraTokens.Background.copy(alpha = 0.85f), Color.Transparent)
                    )
                )
        )
    }
}

@Composable
fun MovieHeroPreviewSection(
    channel: TvChannel?,
    tmdbMovie: TmdbMovie?
) {
    val configuration = LocalConfiguration.current
    val heroHeight = (configuration.screenHeightDp * 0.70f).dp

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(heroHeight)
    ) {
        // Hero Backdrop with Smooth Fade Animation
        AnimatedContent(
            targetState = tmdbMovie?.backdropUrl ?: tmdbMovie?.posterUrl ?: channel?.logo,
            transitionSpec = {
                fadeIn(animationSpec = tween(350)) togetherWith fadeOut(animationSpec = tween(350))
            },
            label = "hero_backdrop"
        ) { backdropUrl ->
            if (!backdropUrl.isNullOrEmpty()) {
                AsyncImage(
                    model = backdropUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .fillMaxSize()
                        .blur(3.dp)
                )
            } else {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(UltraTokens.Surface)
                )
            }
        }

        // Multi-directional cinematic dark gradient scrims
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.horizontalGradient(
                        colors = listOf(
                            UltraTokens.Background.copy(alpha = 0.98f),
                            UltraTokens.Background.copy(alpha = 0.88f),
                            UltraTokens.Background.copy(alpha = 0.45f),
                            Color.Transparent
                        )
                    )
                )
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            Color.Transparent,
                            UltraTokens.Background.copy(alpha = 0.5f),
                            UltraTokens.Background
                        )
                    )
                )
        )

        // Hero Info (Positioned at top-left so it NEVER overlaps with movie rows)
        Column(
            modifier = Modifier
                .fillMaxWidth(0.65f)
                .padding(start = 32.dp, top = 20.dp, end = 16.dp),
            verticalArrangement = Arrangement.Top
        ) {
            // Category & 4K Badges
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(4.dp))
                        .background(UltraTokens.Accent)
                        .padding(horizontal = 7.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = "4K CINEMA",
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        color = Color.White,
                        letterSpacing = 1.sp
                    )
                }
                if (!channel?.group.isNullOrBlank()) {
                    Text(
                        text = channel!!.group,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = UltraTokens.TextSecondary
                    )
                }
            }

            Spacer(modifier = Modifier.height(6.dp))

            // Movie Title
            val title = tmdbMovie?.title ?: channel?.name ?: ""
            Text(
                text = title,
                fontSize = 32.sp,
                fontWeight = FontWeight.ExtraBold,
                color = UltraTokens.Text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )

            Spacer(modifier = Modifier.height(6.dp))

            // Metadata Row (Rating, Year, Quality)
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (tmdbMovie != null && tmdbMovie.rating > 0) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = Icons.Default.Star,
                            contentDescription = null,
                            tint = Color(0xFFFFB800),
                            modifier = Modifier.size(14.dp)
                        )
                        Text(
                            text = String.format("%.1f", tmdbMovie.rating),
                            color = UltraTokens.Text,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                    Text("•", color = UltraTokens.TextSecondary, fontSize = 13.sp)
                }

                val year = tmdbMovie?.releaseDate?.take(4)
                if (!year.isNullOrEmpty()) {
                    Text(
                        text = year,
                        color = UltraTokens.TextSecondary,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium
                    )
                    Text("•", color = UltraTokens.TextSecondary, fontSize = 13.sp)
                }

                Text(
                    text = "Ultra HD",
                    color = UltraTokens.TextSecondary,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }

            Spacer(modifier = Modifier.height(6.dp))

            // Overview Synopsis (Max 2 clean lines)
            Text(
                text = tmdbMovie?.overview ?: "Click to stream this movie in high definition.",
                color = UltraTokens.TextSecondary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                fontSize = 13.sp,
                lineHeight = 18.sp
            )
        }
    }
}

@Composable
private fun CategoryChip(
    title: String,
    count: Int,
    isSelected: Boolean,
    onClick: () -> Unit
) {
    var isFocused by remember { mutableStateOf(false) }
    val bgColor = when {
        isFocused -> Color.White
        isSelected -> UltraTokens.Accent
        else -> Color.White.copy(alpha = 0.08f)
    }
    val textColor = when {
        isFocused -> Color.Black
        isSelected -> Color.White
        else -> UltraTokens.TextSecondary
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .clip(RoundedCornerShape(20.dp))
            .background(bgColor)
            .border(
                1.dp,
                if (isFocused) Color.White else Color.White.copy(alpha = 0.15f),
                RoundedCornerShape(20.dp)
            )
            .onFocusChanged { isFocused = it.isFocused }
            .onKeyEvent { keyEvent ->
                if (keyEvent.nativeKeyEvent.action == android.view.KeyEvent.ACTION_DOWN &&
                    (keyEvent.nativeKeyEvent.keyCode == android.view.KeyEvent.KEYCODE_DPAD_CENTER ||
                     keyEvent.nativeKeyEvent.keyCode == android.view.KeyEvent.KEYCODE_ENTER ||
                     keyEvent.nativeKeyEvent.keyCode == android.view.KeyEvent.KEYCODE_NUMPAD_ENTER)) {
                    onClick()
                    true
                } else false
            }
            .clickable { onClick() }
            .padding(horizontal = 14.dp, vertical = 6.dp)
            .focusable()
    ) {
        Text(
            text = title,
            fontSize = 12.sp,
            fontWeight = if (isSelected || isFocused) FontWeight.Bold else FontWeight.Medium,
            color = textColor
        )
        Spacer(Modifier.width(6.dp))
        Text(
            text = "$count",
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (isFocused) Color.Black.copy(alpha = 0.6f) else textColor.copy(alpha = 0.7f)
        )
    }
}

@Composable
fun MoviePosterCard(
    channel: TvChannel,
    tmdbService: TmdbService,
    onFocus: () -> Unit,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    var isFocused by remember { mutableStateOf(false) }
    var tmdbMovie by remember { mutableStateOf<TmdbMovie?>(null) }
    
    val scope = rememberCoroutineScope()
    var fetchJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }

    val scale by animateFloatAsState(
        targetValue = if (isFocused) 1.06f else 1f,
        animationSpec = tween(durationMillis = 100),
        label = "card_scale"
    )
    
    Box(
        modifier = modifier
            .fillMaxWidth()
            .aspectRatio(2f / 3f)
            .scale(scale)
            .then(
                if (isFocused) {
                    Modifier.border(
                        width = 2.5.dp,
                        color = Color.White,
                        shape = RoundedCornerShape(10.dp)
                    )
                } else {
                    Modifier.border(
                        width = 1.dp,
                        color = Color.White.copy(alpha = 0.08f),
                        shape = RoundedCornerShape(10.dp)
                    )
                }
            )
            .clip(RoundedCornerShape(10.dp))
            .background(UltraTokens.Surface)
            .onFocusChanged {
                isFocused = it.isFocused 
                if (it.isFocused) {
                    onFocus()
                    fetchJob?.cancel()
                    fetchJob = scope.launch {
                        delay(180)
                        if (tmdbMovie == null) {
                            tmdbMovie = tmdbService.findMovie(channel.name)
                        }
                    }
                }
            }
            .onKeyEvent { keyEvent ->
                if (keyEvent.nativeKeyEvent.action == android.view.KeyEvent.ACTION_DOWN &&
                    (keyEvent.nativeKeyEvent.keyCode == android.view.KeyEvent.KEYCODE_DPAD_CENTER ||
                     keyEvent.nativeKeyEvent.keyCode == android.view.KeyEvent.KEYCODE_ENTER ||
                     keyEvent.nativeKeyEvent.keyCode == android.view.KeyEvent.KEYCODE_NUMPAD_ENTER)) {
                    onClick()
                    true
                } else false
            }
            .clickable { onClick() }
            .focusable(),
        contentAlignment = Alignment.Center
    ) {
        // Poster Image or Fallback Logo
        val posterUrl = tmdbMovie?.posterUrl ?: channel.logo
        if (!posterUrl.isNullOrEmpty()) {
            AsyncImage(
                model = posterUrl,
                contentDescription = channel.name,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
            
            // Bottom Subtle Title Bar on Poster
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .align(Alignment.BottomCenter)
                    .background(
                        Brush.verticalGradient(
                            listOf(Color.Transparent, Color.Black.copy(alpha = 0.85f))
                        )
                    )
                    .padding(horizontal = 8.dp, vertical = 6.dp)
            ) {
                Text(
                    text = tmdbMovie?.title ?: channel.name,
                    color = Color.White,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        } else {
            // High quality fallback card
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.linearGradient(
                            listOf(Color(0xFF1E222D), Color(0xFF12151C))
                        )
                    )
                    .padding(10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Movie,
                    contentDescription = null,
                    tint = UltraTokens.Accent,
                    modifier = Modifier.size(32.dp)
                )
                Spacer(modifier = Modifier.height(10.dp))
                Text(
                    text = channel.name,
                    color = Color.White,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.Center
                )
            }
        }

        // Rating Badge (Top End)
        if (tmdbMovie != null && tmdbMovie!!.rating > 0) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(6.dp)
                    .clip(RoundedCornerShape(4.dp))
                    .background(Color.Black.copy(alpha = 0.75f))
                    .padding(horizontal = 5.dp, vertical = 2.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Icon(
                        imageVector = Icons.Default.Star,
                        contentDescription = null,
                        tint = Color(0xFFFFB800),
                        modifier = Modifier.size(10.dp)
                    )
                    Text(
                        text = String.format("%.1f", tmdbMovie!!.rating),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        color = Color.White
                    )
                }
            }
        }
    }
}
