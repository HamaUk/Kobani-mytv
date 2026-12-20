package com.kobani4k.app.tv.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import com.kobani4k.app.tv.data.TmdbMovie
import com.kobani4k.app.tv.data.TmdbService
import com.kobani4k.app.tv.ui.theme.UltraTokens
import kotlinx.coroutines.delay

@Composable
fun MovieDetailScreen(
    channelName: String,
    streamUrl: String,
    logoUrl: String?,
    onBack: () -> Unit,
    onPlay: () -> Unit
) {
    BackHandler { onBack() }

    val context = LocalContext.current
    val tmdbService = remember { TmdbService().init(context) }
    var tmdbMovie by remember { mutableStateOf<TmdbMovie?>(null) }
    var isLoading by remember { mutableStateOf(true) }

    val playFocusRequester = remember { FocusRequester() }

    LaunchedEffect(channelName) {
        tmdbMovie = tmdbService.findMovie(channelName)
        isLoading = false
        delay(120)
        runCatching { playFocusRequester.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(UltraTokens.Background)
    ) {
        // High-res Backdrop Image with Blur
        val backdropUrl = tmdbMovie?.backdropUrl ?: tmdbMovie?.posterUrl ?: logoUrl
        if (!backdropUrl.isNullOrEmpty()) {
            AsyncImage(
                model = backdropUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxSize()
                    .blur(10.dp)
            )
        }

        // Multi-layered cinematic gradient overlays
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.horizontalGradient(
                        colors = listOf(
                            UltraTokens.Background.copy(alpha = 0.96f),
                            UltraTokens.Background.copy(alpha = 0.85f),
                            UltraTokens.Background.copy(alpha = 0.4f),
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
                            UltraTokens.Background.copy(alpha = 0.4f),
                            UltraTokens.Background.copy(alpha = 0.95f)
                        )
                    )
                )
        )

        // Main content layout
        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(56.dp),
            verticalAlignment = Alignment.Bottom
        ) {
            // Left side: Poster
            val posterUrl = tmdbMovie?.posterUrl ?: logoUrl
            if (!posterUrl.isNullOrEmpty()) {
                AsyncImage(
                    model = posterUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .width(220.dp)
                        .height(330.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .border(1.5.dp, Color.White.copy(alpha = 0.15f), RoundedCornerShape(12.dp))
                )
                Spacer(modifier = Modifier.width(48.dp))
            }

            // Right side: Metadata & Actions
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.Bottom
            ) {
                // Category pill
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(4.dp))
                        .background(UltraTokens.Accent)
                        .padding(horizontal = 8.dp, vertical = 3.dp)
                ) {
                    Text(
                        text = "KOBANI 4K CINEMA",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        color = Color.White,
                        letterSpacing = 1.sp
                    )
                }

                Spacer(modifier = Modifier.height(10.dp))

                // Title
                val title = tmdbMovie?.title ?: channelName
                Text(
                    text = title,
                    fontSize = 42.sp,
                    fontWeight = FontWeight.ExtraBold,
                    color = UltraTokens.Text,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )

                Spacer(modifier = Modifier.height(12.dp))

                // Metadata (Rating, Year, Quality)
                Row(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (tmdbMovie != null && tmdbMovie!!.rating > 0) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(
                                imageVector = Icons.Default.Star,
                                contentDescription = null,
                                tint = Color(0xFFFFB800),
                                modifier = Modifier.size(18.dp)
                            )
                            Text(
                                text = String.format("%.1f", tmdbMovie!!.rating),
                                color = UltraTokens.Text,
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                        Text("•", color = UltraTokens.TextSecondary, fontSize = 16.sp)
                    }

                    val year = tmdbMovie?.releaseDate?.take(4)
                    if (!year.isNullOrEmpty()) {
                        Text(
                            text = year,
                            color = UltraTokens.TextSecondary,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Medium
                        )
                        Text("•", color = UltraTokens.TextSecondary, fontSize = 16.sp)
                    }

                    Text(
                        text = "Ultra HD 4K",
                        color = UltraTokens.TextSecondary,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }

                Spacer(modifier = Modifier.height(18.dp))

                // Overview
                Text(
                    text = tmdbMovie?.overview ?: "Stream this movie on demand with crystal clear quality.",
                    color = UltraTokens.TextSecondary,
                    fontSize = 15.sp,
                    lineHeight = 22.sp,
                    maxLines = 5,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth(0.88f)
                )

                Spacer(modifier = Modifier.height(28.dp))

                // Action Buttons
                var playFocused by remember { mutableStateOf(false) }
                val playBgColor = if (playFocused) Color.White else UltraTokens.Accent
                val playContentColor = if (playFocused) Color.Black else Color.White
                val playScale by animateFloatAsState(if (playFocused) 1.06f else 1f, label = "play_btn_scale")
                
                Box(
                    modifier = Modifier
                        .scale(playScale)
                        .focusRequester(playFocusRequester)
                        .onFocusChanged { playFocused = it.isFocused }
                        .clip(RoundedCornerShape(10.dp))
                        .background(playBgColor)
                        .clickable { onPlay() }
                        .focusable()
                        .padding(horizontal = 32.dp, vertical = 14.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = Icons.Default.PlayArrow, 
                            contentDescription = null, 
                            tint = playContentColor, 
                            modifier = Modifier.size(24.dp)
                        )
                        Spacer(modifier = Modifier.width(10.dp))
                        Text(
                            text = "Play Movie", 
                            fontSize = 16.sp, 
                            fontWeight = FontWeight.Bold, 
                            color = playContentColor
                        )
                    }
                }
            }
        }
        
        // Back Button (Top Left)
        IconButton(
            onClick = onBack,
            modifier = Modifier
                .padding(28.dp)
                .align(Alignment.TopStart)
                .background(Color.Black.copy(alpha = 0.5f), RoundedCornerShape(50))
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                contentDescription = "Back",
                tint = UltraTokens.Text,
                modifier = Modifier.size(24.dp)
            )
        }
    }
}
