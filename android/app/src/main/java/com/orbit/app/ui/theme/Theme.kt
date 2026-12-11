package com.orbit.app.ui.theme

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

val OrbitIndigo = Color(0xFF5B6EF5)
val OrbitMist = Color(0xFFF4F7FC)
val OrbitInk = Color(0xFF1D2433)
val OrbitSubInk = Color(0xFF6B7385)
val OrbitMint = Color(0xFF4FBFA3)
val OrbitAmber = Color(0xFFE0A34C)

private val OrbitColors = lightColorScheme(
    primary = OrbitIndigo,
    onPrimary = Color.White,
    primaryContainer = Color(0xFFE4E8FF),
    onPrimaryContainer = Color(0xFF232C6B),
    secondary = OrbitMint,
    onSecondary = Color.White,
    background = OrbitMist,
    onBackground = OrbitInk,
    surface = Color.White,
    onSurface = OrbitInk,
    surfaceVariant = Color(0xFFEFF2F9),
    onSurfaceVariant = OrbitSubInk,
    outline = Color(0xFFD8DEEA),
    error = Color(0xFFC4655A)
)

private val OrbitTypography = Typography(
    displaySmall = TextStyle(fontSize = 44.sp, fontWeight = FontWeight.Light, color = OrbitInk),
    headlineMedium = TextStyle(fontSize = 26.sp, fontWeight = FontWeight.Medium, color = OrbitInk),
    titleLarge = TextStyle(fontSize = 20.sp, fontWeight = FontWeight.Medium, color = OrbitInk),
    titleMedium = TextStyle(fontSize = 16.sp, fontWeight = FontWeight.Medium, color = OrbitInk),
    bodyLarge = TextStyle(fontSize = 15.sp, lineHeight = 23.sp, color = OrbitInk),
    bodyMedium = TextStyle(fontSize = 13.sp, lineHeight = 20.sp, color = OrbitSubInk),
    labelLarge = TextStyle(fontSize = 14.sp, fontWeight = FontWeight.Medium, color = OrbitInk)
)

private val OrbitShapes = Shapes(
    extraSmall = RoundedCornerShape(10.dp),
    small = RoundedCornerShape(14.dp),
    medium = RoundedCornerShape(20.dp),
    large = RoundedCornerShape(26.dp),
    extraLarge = RoundedCornerShape(32.dp)
)

@Composable
fun OrbitTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = OrbitColors,
        typography = OrbitTypography,
        shapes = OrbitShapes,
        content = content
    )
}
