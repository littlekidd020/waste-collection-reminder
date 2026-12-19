package nz.bindaynz.app.ui

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.OpenInNew
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import nz.bindaynz.app.core.*

@Composable
fun GuideScreen(council: Council, subtitle: (BinType) -> String? = { null }) {
    var lookup by rememberSaveable { mutableStateOf(false) }
    val bins = council.services.sortedBy { it.ordinal }
    val pager = rememberPagerState { bins.size }
    val scope = rememberCoroutineScope()
    Column(Modifier.fillMaxSize()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(start = 24.dp, end = 12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("Guide", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            IconButton(onClick = { lookup = true }) {
                Icon(Icons.Default.Search, "Find an item")
            }
        }
        HorizontalPager(pager, Modifier.weight(1f), key = { bins[it].name }) { page ->
            val bin = bins[page]
            val guide = remember(bin, council) { bin.guide(council) }
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(horizontal = 26.dp, vertical = 12.dp)
            ) {
                GuideLabel(subtitle(bin) ?: council.name)
                Text(
                    bin.displayName, Modifier.padding(top = 6.dp).semantics { heading() },
                    style = MaterialTheme.typography.displayMedium,
                    fontWeight = FontWeight.Medium, letterSpacing = (-1.7).sp
                )
                Box(
                    Modifier.fillMaxWidth().height(274.dp).drawBehind {
                        val centre = Offset(size.width / 2, size.height * .87f)
                        scale(1f, .28f, centre) {
                            drawCircle(
                                Brush.radialGradient(
                                    listOf(Color(0x60301c11), Color(0x28987450), Color.Transparent),
                                    centre, size.width / 2
                                ),
                                size.width / 2, centre
                            )
                        }
                    },
                    contentAlignment = Alignment.Center
                ) {
                    BinProp(bin, Modifier.height(274.dp).graphicsLayer { scaleX = 1.49f; scaleY = 1.49f })
                }
                Row(
                    Modifier.fillMaxWidth().selectableGroup().padding(bottom = 16.dp),
                    horizontalArrangement = Arrangement.Center
                ) {
                    bins.forEachIndexed { index, option ->
                        val selected = index == page
                        Box(
                            Modifier.size(48.dp).selectable(selected, role = Role.Tab) {
                                scope.launch { pager.animateScrollToPage(index) }
                            }.semantics { contentDescription = option.displayName },
                            contentAlignment = Alignment.Center
                        ) {
                            val ring = if (selected) Modifier.border(
                                1.dp, Color(option.lidDeep(isSystemInDarkTheme())), CircleShape
                            ) else Modifier
                            Box(Modifier.size(24.dp).then(ring).padding(5.dp).background(Color(option.lidTone), CircleShape))
                        }
                    }
                }
                val yes = MaterialTheme.colorScheme.primary
                val no = Color(BinType.RUBBISH.lidDeep(isSystemInDarkTheme()))
                BoxWithConstraints(Modifier.fillMaxWidth()) {
                    if (maxWidth < 280.dp || LocalDensity.current.fontScale > 1.3f) {
                        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                            Rules("Yes", guide.acceptedItems, yes)
                            Rules("No", guide.rejectedItems, no)
                        }
                    } else {
                        Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                            Rules("Yes", guide.acceptedItems, yes, Modifier.weight(1f))
                            VerticalDivider()
                            Rules("No", guide.rejectedItems, no, Modifier.weight(1f))
                        }
                    }
                }
                Spacer(Modifier.height(24.dp))
                guide.notes.forEach { Text(it, Modifier.padding(bottom = 12.dp)) }
                GuideLabel("Source")
                GuideLink(sourceTitle("${council.name} guide", guide.sourceUrl), guide.sourceUrl)
                guide.videoId?.let { GuideLink("Watch the council video", "https://www.youtube.com/watch?v=$it") }
                Text(
                    independentNote(council), Modifier.padding(top = 12.dp),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
    if (lookup) LookupSheet(council) { lookup = false }
}

@Composable
private fun Rules(title: String, items: List<String>, color: Color, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        GuideLabel(title, color)
        items.forEach { Text(it) }
    }
}

@Composable
internal fun GuideLabel(text: String, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Text(
        text.uppercase(), Modifier.semantics { heading() }, color = color,
        style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
        letterSpacing = 1.4.sp
    )
}

@Composable
internal fun GuideLink(title: String, url: String?) {
    if (url == null) {
        Text(title, style = MaterialTheme.typography.bodyMedium)
        return
    }
    val context = LocalContext.current
    val handler = LocalUriHandler.current
    TextButton(onClick = {
        try {
            handler.openUri(url)
        } catch (_: IllegalArgumentException) {
            Toast.makeText(context, "No app could open this link.", Toast.LENGTH_SHORT).show()
        }
    }) {
        Text(title, Modifier.weight(1f, fill = false))
        Spacer(Modifier.width(8.dp))
        Icon(Icons.Default.OpenInNew, null, Modifier.size(18.dp))
    }
}

/** "Kaipara District Council guide (kaipara.govt.nz)": the official source's address, always visible. */
internal fun sourceTitle(title: String, url: String?): String {
    val host = url?.let { android.net.Uri.parse(it).host?.removePrefix("www.") } ?: return title
    return "$title ($host)"
}

internal fun independentNote(council: Council? = null): String {
    val whom = council?.let { "${it.name} or any other" } ?: "any"
    return "Bin Day NZ is an independent app. It isn’t made by, affiliated with or endorsed by $whom council " +
        "or government agency. Council rules and dates come from each council’s official website, which stays " +
        "the source to check."
}
