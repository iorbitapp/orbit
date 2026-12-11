package com.orbit.app.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.orbit.app.ui.theme.OrbitIndigo
import com.orbit.app.ui.theme.OrbitSubInk

data class LiquidGlassTab(
    val route: String,
    val label: String,
    val icon: @Composable (selected: Boolean, label: String) -> Unit
)

/**
 * 悬浮式液态玻璃底部导航：半透明冷色玻璃底、顶部高光与柔光斑、
 * 选中态胶囊和高亮描边，避免 Material 默认导航栏的厚重色块。
 */
@Composable
fun LiquidGlassBottomBar(
    tabs: List<LiquidGlassTab>,
    selectedRoute: String?,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val barShape = RoundedCornerShape(30.dp)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 10.dp)
            .shadow(
                elevation = 22.dp,
                shape = barShape,
                ambientColor = Color(0x265B6EF5),
                spotColor = Color(0x264FBFA3)
            )
            .clip(barShape)
            .background(
                Brush.linearGradient(
                    listOf(
                        Color(0xECFFFFFF),
                        Color(0xC9E8F4FF),
                        Color(0xE4F7F1FF)
                    )
                )
            )
            .border(
                width = 1.25.dp,
                brush = Brush.linearGradient(
                    listOf(Color(0xF2FFFFFF), Color(0x6B5B6EF5), Color(0xB3FFFFFF))
                ),
                shape = barShape
            )
            .height(76.dp)
    ) {
        // 上半部反光，模拟玻璃的折射层
        Box(
            Modifier
                .matchParentSize()
                .clip(barShape)
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0x4DFFFFFF), Color.Transparent),
                        startY = 0f,
                        endY = 320f
                    )
                )
        )
        Box(
            Modifier
                .align(Alignment.TopStart)
                .offset(x = (-28).dp, y = (-18).dp)
                .size(150.dp, 48.dp)
                .blur(20.dp)
                .background(
                    Brush.radialGradient(listOf(Color(0x3D5B6EF5), Color.Transparent)),
                    CircleShape
                )
        )
        Box(
            Modifier
                .align(Alignment.TopEnd)
                .offset(x = 22.dp, y = (-12).dp)
                .size(110.dp, 36.dp)
                .blur(18.dp)
                .background(
                    Brush.radialGradient(listOf(Color(0x404FBFA3), Color.Transparent)),
                    CircleShape
                )
        )
        Box(
            Modifier
                .align(Alignment.TopCenter)
                .padding(top = 7.dp)
                .height(1.dp)
                .fillMaxWidth(0.58f)
                .background(
                    Brush.horizontalGradient(
                        listOf(Color.Transparent, Color(0xE6FFFFFF), Color.Transparent)
                    ),
                    RoundedCornerShape(50)
                )
        )
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 6.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically
        ) {
            tabs.forEach { tab ->
                LiquidGlassTabItem(
                    tab = tab,
                    selected = tab.route == selectedRoute,
                    modifier = Modifier.weight(1f),
                    onClick = { onSelect(tab.route) }
                )
            }
        }
    }
}

@Composable
private fun RowScope.LiquidGlassTabItem(
    tab: LiquidGlassTab,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val scale by animateFloatAsState(
        targetValue = if (selected) 1.04f else 1f,
        animationSpec = spring(dampingRatio = 0.7f, stiffness = 420f),
        label = "tabScale"
    )
    val tint by animateColorAsState(
        targetValue = if (selected) OrbitIndigo else OrbitSubInk,
        animationSpec = spring(dampingRatio = 0.7f, stiffness = 420f),
        label = "tabTint"
    )
    val itemShape = RoundedCornerShape(24.dp)
    Column(
        modifier = modifier
            .height(64.dp)
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(itemShape)
            .background(
                brush = if (selected) {
                    Brush.linearGradient(
                        listOf(Color(0x3D5B6EF5), Color(0x244FBFA3))
                    )
                } else {
                    Brush.linearGradient(listOf(Color.Transparent, Color.Transparent))
                },
                shape = itemShape
            )
            .border(
                width = 1.dp,
                color = if (selected) Color(0xA6FFFFFF) else Color.Transparent,
                shape = itemShape
            )
            .clickable(onClick = onClick)
            .semantics(mergeDescendants = true) { contentDescription = tab.label },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Box(Modifier.size(30.dp), contentAlignment = Alignment.Center) {
            // 每个图标独立的玻璃透镜：冷色半透明底 + 白色边缘高光
            Box(
                Modifier
                    .matchParentSize()
                    .shadow(
                        elevation = if (selected) 8.dp else 4.dp,
                        shape = CircleShape,
                        ambientColor = Color(0x1F5B6EF5),
                        spotColor = Color(0x1F5B6EF5)
                    )
                    .clip(CircleShape)
                    .background(
                        Brush.linearGradient(
                            listOf(
                                Color(0xBFFFFFFF),
                                if (selected) Color(0x59FFFFFF) else Color(0x3DE8F0FF)
                            )
                        )
                    )
                    .border(
                        width = 0.75.dp,
                        color = if (selected) Color(0xD9FFFFFF) else Color(0x99FFFFFF),
                        shape = CircleShape
                    )
            )
            if (selected) {
                Box(
                    Modifier
                        .matchParentSize()
                        .clip(CircleShape)
                        .background(
                            Brush.radialGradient(
                                listOf(Color(0x66FFFFFF), Color.Transparent)
                            )
                        )
                )
            }
            tab.icon(selected, tab.label)
        }
        Spacer(Modifier.height(2.dp))
        Text(
            text = tab.label,
            color = tint,
            style = MaterialTheme.typography.labelSmall.copy(
                fontSize = 11.sp,
                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
            )
        )
    }
}

private data class GlassIconColors(val tint: Color, val accent: Color, val light: Color)

private fun glassIconColors(selected: Boolean): GlassIconColors {
    val cool = Color(0xFF6B7385)
    return if (selected) {
        GlassIconColors(OrbitIndigo, Color(0xFFFFB85C), Color(0xFFFFD98A))
    } else {
        GlassIconColors(cool, cool, Color(0xFFB6BDCC))
    }
}

/** 四个图标共用的轨道弧线与暖色轨道点，保证视觉语言统一。 */
private fun DrawScope.drawOrbitAccent(tint: Color, accent: Color) {
    val w = size.width
    val h = size.height
    drawArc(
        color = tint.copy(alpha = 0.55f),
        startAngle = 202f,
        sweepAngle = 136f,
        useCenter = false,
        topLeft = Offset(w * 0.08f, h * 0.10f),
        size = Size(w * 0.84f, h * 0.78f),
        style = Stroke(width = 1.6.dp.toPx())
    )
    drawCircle(
        color = accent,
        radius = 2.2.dp.toPx(),
        center = Offset(w * 0.82f, h * 0.36f)
    )
}

/** “今日”：地平线上升起的太阳，外侧一道 Orbit 轨道弧线。 */
@Composable
fun TodayGlassIcon(selected: Boolean, label: String) {
    val (tint, accent, light) = glassIconColors(selected)
    androidx.compose.foundation.Canvas(
        Modifier
            .size(24.dp)
            .semantics { contentDescription = label }
    ) {
        val w = size.width
        val h = size.height
        val horizon = h * 0.72f
        drawArc(
            brush = Brush.verticalGradient(
                listOf(light, accent),
                startY = h * 0.24f,
                endY = horizon
            ),
            startAngle = 180f,
            sweepAngle = 180f,
            useCenter = true,
            topLeft = Offset(w * 0.25f, h * 0.26f),
            size = Size(w * 0.5f, h * 0.5f)
        )
        drawOrbitAccent(tint, accent)
        drawLine(
            color = tint,
            start = Offset(w * 0.12f, horizon),
            end = Offset(w * 0.88f, horizon),
            strokeWidth = 1.8.dp.toPx(),
            cap = StrokeCap.Round
        )
    }
}

/** “记录”：三根高低不同的圆头刻度，配一条基线与共用轨道弧线。 */
@Composable
fun RecordsGlassIcon(selected: Boolean, label: String) {
    val (tint, accent, light) = glassIconColors(selected)
    androidx.compose.foundation.Canvas(
        Modifier
            .size(24.dp)
            .semantics { contentDescription = label }
    ) {
        val w = size.width
        val h = size.height
        val base = h * 0.72f
        val barBrush = Brush.verticalGradient(
            listOf(light, accent),
            startY = h * 0.24f,
            endY = base
        )
        listOf(0.32f to 0.52f, 0.50f to 0.34f, 0.68f to 0.60f).forEach { (x, top) ->
            drawLine(
                brush = barBrush,
                start = Offset(w * x, base),
                end = Offset(w * x, h * top),
                strokeWidth = 3.4.dp.toPx(),
                cap = StrokeCap.Round
            )
        }
        drawLine(
            color = tint.copy(alpha = 0.45f),
            start = Offset(w * 0.18f, h * 0.80f),
            end = Offset(w * 0.82f, h * 0.80f),
            strokeWidth = 1.4.dp.toPx(),
            cap = StrokeCap.Round
        )
        drawOrbitAccent(tint, accent)
    }
}

/** “光子”：渐变闪电，配共用轨道弧线与轨道点。 */
@Composable
fun PhotonGlassIcon(selected: Boolean, label: String) {
    val (tint, accent, light) = glassIconColors(selected)
    androidx.compose.foundation.Canvas(
        Modifier
            .size(24.dp)
            .semantics { contentDescription = label }
    ) {
        val w = size.width
        val h = size.height
        val bolt = Path().apply {
            moveTo(w * 0.56f, h * 0.14f)
            lineTo(w * 0.30f, h * 0.54f)
            lineTo(w * 0.49f, h * 0.54f)
            lineTo(w * 0.42f, h * 0.86f)
            lineTo(w * 0.72f, h * 0.42f)
            lineTo(w * 0.53f, h * 0.42f)
            close()
        }
        drawPath(
            path = bolt,
            brush = Brush.verticalGradient(
                listOf(light, accent),
                startY = h * 0.14f,
                endY = h * 0.86f
            )
        )
        drawOrbitAccent(tint, accent)
    }
}

/** “我的”：头像圆与肩部弧线，配共用轨道弧线与轨道点。 */
@Composable
fun ProfileGlassIcon(selected: Boolean, label: String) {
    val (tint, accent, light) = glassIconColors(selected)
    androidx.compose.foundation.Canvas(
        Modifier
            .size(24.dp)
            .semantics { contentDescription = label }
    ) {
        val w = size.width
        val h = size.height
        val bodyBrush = Brush.verticalGradient(
            listOf(light, accent),
            startY = h * 0.22f,
            endY = h * 0.88f
        )
        drawCircle(
            brush = bodyBrush,
            radius = w * 0.15f,
            center = Offset(w * 0.50f, h * 0.38f)
        )
        drawArc(
            brush = bodyBrush,
            startAngle = 0f,
            sweepAngle = 180f,
            useCenter = true,
            topLeft = Offset(w * 0.26f, h * 0.54f),
            size = Size(w * 0.48f, h * 0.34f)
        )
        drawOrbitAccent(tint, accent)
    }
}
