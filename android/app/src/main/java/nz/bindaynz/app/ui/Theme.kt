package nz.bindaynz.app.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.*
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.*
import nz.bindaynz.app.R
import nz.bindaynz.app.core.BinType

private val light = lightColorScheme(
    primary = Color(0xFF35463B), onPrimary = Color.White,
    primaryContainer = Color(0xFFD5E2D5), onPrimaryContainer = Color(0xFF26372B),
    secondary = Color(0xFF735442), secondaryContainer = Color(0xFFD5E2D5),
    onSecondaryContainer = Color(0xFF35463B), background = Color(0xFFF5F0E8),
    surface = Color(0xFFF5F0E8), surfaceVariant = Color(0xFFEBE4D9),
    surfaceContainer = Color(0xFFEBE4D9), surfaceContainerLow = Color(0xFFF1EBE1),
    surfaceContainerHigh = Color(0xFFE8E1D6), surfaceContainerHighest = Color(0xFFE2DACE),
    onBackground = Color(0xFF2B2622), onSurface = Color(0xFF2B2622),
    onSurfaceVariant = Color(0xFF6F675F), outline = Color(0xFF83796F), outlineVariant = Color(0xFFD9D1C4)
)
private val dark = darkColorScheme(
    primary = Color(0xFF9DBBA6), onPrimary = Color(0xFF17291C),
    primaryContainer = Color(0xFF35463B), onPrimaryContainer = Color(0xFFD5E2D5),
    secondary = Color(0xFFE6BA9C), secondaryContainer = Color(0xFF35463B),
    onSecondaryContainer = Color(0xFFBED7C4), background = Color(0xFF1C1916),
    surface = Color(0xFF1C1916), surfaceVariant = Color(0xFF27221E),
    surfaceContainer = Color(0xFF27221E), surfaceContainerLow = Color(0xFF231F1B),
    surfaceContainerHigh = Color(0xFF312B26), surfaceContainerHighest = Color(0xFF3C352F),
    onBackground = Color(0xFFF2ECE3), onSurface = Color(0xFFF2ECE3),
    onSurfaceVariant = Color(0xFFB6ACA0), outline = Color(0xFFA69C90), outlineVariant = Color(0xFF433B34)
)

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun BinTheme(content: @Composable () -> Unit) {
    MaterialExpressiveTheme(colorScheme = if (isSystemInDarkTheme()) dark else light, content = content)
}

val BinType.prop: Int get() = when (this) {
    BinType.RUBBISH -> R.drawable.prop_rubbish
    BinType.RECYCLING -> R.drawable.prop_recycling
    BinType.FOOD_SCRAPS -> R.drawable.prop_food_scraps
    BinType.GLASS -> R.drawable.prop_glass
    BinType.GARDEN_WASTE -> R.drawable.prop_garden_waste
    BinType.ORGANICS -> R.drawable.prop_organics
    BinType.INORGANIC -> R.drawable.prop_inorganic
}

@Composable
fun BinProp(bin: BinType, modifier: Modifier) {
    val rim = if (isSystemInDarkTheme()) ColorFilter.colorMatrix(ColorMatrix().apply {
        setToScale(1.14f, 1.14f, 1.14f, 1f)
    }) else null
    Image(painterResource(bin.prop), null, modifier, colorFilter = rim)
}

@Composable
fun Stage(bins: List<BinType>, modifier: Modifier) {
    val night = isSystemInDarkTheme()
    BoxWithConstraints(modifier.drawBehind {
        val middle = Offset(size.width / 2, size.height * if (night) .67f else .86f)
        scale(1f, if (night) .84f else .32f, middle) {
            drawCircle(Brush.radialGradient(listOf(Color(if (night) 0x66966440 else 0x35987450),
                Color.Transparent), middle, size.width * .61f), size.width * .61f, middle)
        }
        val ground = Offset(size.width / 2, size.height * .888f)
        scale(1f, .15f, ground) {
            drawCircle(Brush.radialGradient(listOf(Color(0x77301C11), Color.Transparent),
                ground, size.width * .45f), size.width * .45f, ground)
        }
    }, contentAlignment = Alignment.Center) {
        val h = minOf(maxHeight, maxWidth * .86f, maxWidth * 2f / bins.size.coerceAtLeast(1))
        for (i in bins.indices.reversed()) {
            val front = i == 0
            val x = (i - bins.lastIndex / 2f) * if (bins.size > 2) .41f else .33f
            BinProp(bins[i], Modifier.offset(h * x, h * if (front) .02f else -.025f)
                .requiredSize(h * .82f, h * if (front) 1.31f else 1.28f))
        }
    }
}

@Composable
fun Lid(bin: BinType, size: Dp = 11.dp) {
    Box(Modifier.size(size).background(Color(bin.lidTone), CircleShape).drawBehind {
        drawCircle(Brush.radialGradient(listOf(Color(0x66FFFFFF), Color.Transparent, Color(0x33000000)),
            Offset(this.size.width * .34f, this.size.height * .25f), this.size.width * .8f))
    })
}
