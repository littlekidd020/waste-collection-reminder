package nz.bindaynz.app.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.SystemClock
import android.util.Log
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import nz.bindaynz.app.core.*
import nz.bindaynz.app.lens.LensReading
import nz.bindaynz.app.lens.LensRecognizer
import nz.bindaynz.app.lens.LensTracker
import nz.bindaynz.app.lens.centreSquare

private sealed interface Phase {
    data object Starting : Phase
    data object Looking : Phase
    data object Unavailable : Phase
    data class Found(val item: LensItem, val others: List<LensItem>) : Phase
    data class Unsure(val items: List<LensItem>) : Phase
}

/** The part of the viewfinder that is read: a square this share of its shorter side. The frame drawn on it matches. */
private const val FRAME_SHARE = .8f

/** The least time between the starts of two readings, to spare the battery. The tracker was tuned at three a second. */
private const val READING_INTERVAL_MS = 330L

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SortScreen(council: Council) {
    val context = LocalContext.current
    fun permitted() = ContextCompat.checkSelfPermission(
        context, Manifest.permission.CAMERA
    ) == PackageManager.PERMISSION_GRANTED

    var preview by remember { mutableStateOf(permitted()) }
    var denied by remember { mutableStateOf(false) }
    var cameraError by remember { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    var recognizer by remember { mutableStateOf<LensRecognizer?>(null) }
    var phase by remember { mutableStateOf<Phase>(Phase.Starting) }
    var lookup by rememberSaveable { mutableStateOf(false) }
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        preview = it
        denied = !it
    }
    fun look() {
        if (recognizer != null) phase = Phase.Looking
        cameraError = false
        attempt++
        if (permitted()) preview = true else request.launch(Manifest.permission.CAMERA)
    }
    LaunchedEffect(Unit) {
        val assets = context.applicationContext.assets
        // Out of memory is an Error, so catch everything: the guide still works without recognition.
        val loaded = withContext(Dispatchers.IO) { runCatching { LensRecognizer.load(assets::open) } }
        loaded.exceptionOrNull()?.let { Log.e("Sort", "Recognition did not load", it) }
        recognizer = loaded.getOrNull()
        phase = if (loaded.isSuccess) Phase.Looking else Phase.Unavailable
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(Color(0xFF26190F))) {
        val panelHeight = maxHeight * .72f
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                if (preview && !cameraError && !lookup) {
                    Viewfinder(
                        attempt, council, recognizer.takeIf { phase == Phase.Looking }, { cameraError = true }
                    ) { reading ->
                        when (reading) {
                            LensReading.Searching -> {}
                            is LensReading.Sure -> phase = Phase.Found(reading.item, reading.others)
                            is LensReading.Unsure -> phase = Phase.Unsure(reading.items)
                        }
                    }
                } else {
                    Icon(Icons.Default.CameraAlt, null, Modifier.size(48.dp), tint = Color(0xFFBCB2A2))
                }
                Text(
                    council.name,
                    Modifier.align(Alignment.TopCenter).fillMaxWidth().background(
                        Brush.verticalGradient(listOf(Color(0xCC26190F), Color.Transparent))
                    ).padding(18.dp),
                    style = MaterialTheme.typography.titleMedium, color = Color.White, textAlign = TextAlign.Center
                )
            }
            Surface(
                Modifier.fillMaxWidth().heightIn(max = panelHeight),
                shape = RoundedCornerShape(topStart = 36.dp, topEnd = 36.dp)
            ) {
                val current = phase
                val live = preview && !cameraError
                key(current) {
                    Column(Modifier.verticalScroll(rememberScrollState()).padding(26.dp)) {
                        val (label, title, message) = when {
                            current is Phase.Found -> Triple("Sort · Found", current.item.name, null)
                            current is Phase.Unsure ->
                                Triple("Sort · No match", "Not sure", "Is it one of these? If not, look again or search the guide.")
                            denied -> Triple("Sort", "Camera off", "Camera access is off. You can still look up an item in the guide.")
                            cameraError ->
                                Triple("Sort", "No camera", "Camera preview unavailable. You can still search the guide.")
                            current == Phase.Unavailable -> Triple(
                                "Sort", "Search only",
                                "Camera recognition couldn’t start on this phone. Search the guide by name to check where an item goes."
                            )
                            !live -> Triple("Sort", "What is it?", "Point your camera at one item to see which bin it goes in.")
                            current == Phase.Starting -> Triple("Sort", "One moment", "Getting ready to recognise items.")
                            else -> Triple("Sort", "Looking…", "Hold one item steady inside the frame.")
                        }
                        GuideLabel(label)
                        Text(
                            title, Modifier.padding(top = 6.dp, bottom = 14.dp).semantics { liveRegion = LiveRegionMode.Polite },
                            style = if (current is Phase.Found) MaterialTheme.typography.displaySmall
                                else MaterialTheme.typography.displayMedium,
                            fontWeight = FontWeight.Medium, letterSpacing = (-1.7).sp
                        )
                        if (message != null) Text(message, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        if (current is Phase.Found) {
                            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                Outcome(checkNotNull(recognizer).catalog, current.item, council)
                            }
                        }
                        if (current is Phase.Unsure) {
                            Spacer(Modifier.height(12.dp))
                            current.items.forEach { item ->
                                OutlinedButton(
                                    onClick = { phase = Phase.Found(item, current.items - item) },
                                    modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp).heightIn(min = 52.dp)
                                ) { Text(item.name, style = MaterialTheme.typography.titleMedium) }
                            }
                        }
                        Spacer(Modifier.height(20.dp))
                        val done = current is Phase.Found || current is Phase.Unsure
                        if (!live || done) {
                            Button(
                                onClick = ::look, modifier = Modifier.fillMaxWidth().heightIn(min = 60.dp),
                                shapes = ButtonDefaults.shapes()
                            ) {
                                Icon(if (done) Icons.Default.Refresh else Icons.Default.CameraAlt, null)
                                Spacer(Modifier.width(10.dp))
                                Text(if (done) "Look again" else "Open camera", style = MaterialTheme.typography.titleMedium)
                            }
                        }
                        if (current is Phase.Found && current.others.isNotEmpty()) {
                            TextButton(
                                onClick = { phase = Phase.Unsure(current.others) },
                                modifier = Modifier.fillMaxWidth().padding(top = 8.dp)
                            ) { Text("Not this?", style = MaterialTheme.typography.titleMedium) }
                        } else {
                            TextButton(onClick = { lookup = true }, modifier = Modifier.fillMaxWidth().padding(top = 8.dp)) {
                                Icon(Icons.Default.Search, null)
                                Spacer(Modifier.width(8.dp))
                                Text("Find it in the guide", style = MaterialTheme.typography.titleMedium)
                            }
                        }
                    }
                }
            }
        }
    }
    if (lookup) LookupSheet(council) {
        lookup = false
        if (recognizer != null) phase = Phase.Looking
    }
}

/** The camera picture. While [recognizer] is not null, frames are read until it has an answer for [onReading]. */
@Composable
private fun Viewfinder(
    attempt: Int, council: Council, recognizer: LensRecognizer?, onError: () -> Unit, onReading: (LensReading) -> Unit,
) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val report by rememberUpdatedState(onReading)
    val view = remember(context) {
        PreviewView(context).apply { implementationMode = PreviewView.ImplementationMode.COMPATIBLE }
    }
    // Written on the main thread, read on the analysis thread.
    val size = remember { AtomicReference(IntSize.Zero) }
    AndroidView(factory = { view }, modifier = Modifier.fillMaxSize().clipToBounds().onSizeChanged(size::set))
    if (recognizer != null) {
        Canvas(Modifier.fillMaxSize()) {
            val side = minOf(this.size.width, this.size.height) * FRAME_SHARE
            drawRoundRect(
                Color.White.copy(alpha = .85f), Offset((this.size.width - side) / 2, (this.size.height - side) / 2),
                Size(side, side), CornerRadius(28.dp.toPx()), Stroke(3.dp.toPx())
            )
        }
    }
    val analysis = remember(owner, view) {
        ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888).build()
    }
    DisposableEffect(owner, view) {
        val future = ProcessCameraProvider.getInstance(context)
        val preview = Preview.Builder().build().apply { setSurfaceProvider(view.surfaceProvider) }
        var provider: ProcessCameraProvider? = null
        var disposed = false
        future.addListener({
            if (!disposed) {
                try {
                    val camera = future.get()
                    provider = camera
                    camera.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis)
                } catch (_: Exception) {
                    onError()
                }
            }
        }, ContextCompat.getMainExecutor(context))
        onDispose {
            disposed = true
            provider?.unbind(preview, analysis)
        }
    }
    DisposableEffect(analysis, attempt, council, recognizer) {
        if (recognizer == null) return@DisposableEffect onDispose { }
        val main = ContextCompat.getMainExecutor(context)
        val tracker = LensTracker(recognizer.catalog, council)
        val stopped = AtomicBoolean(false)
        var started = 0L
        analysis.setAnalyzer(analysisThread) { frame ->
            frame.use {
                val now = SystemClock.elapsedRealtime()
                if (stopped.get() || now - started < READING_INTERVAL_MS) return@setAnalyzer
                val interval = if (started == 0L) READING_INTERVAL_MS else now - started
                started = now
                val guesses = recognizer.read(frame.framed(size.get()))
                // To see readings: adb shell setprop log.tag.Sort DEBUG
                if (Log.isLoggable("Sort", Log.DEBUG)) {
                    Log.d("Sort", "${SystemClock.elapsedRealtime() - now} ms: " +
                        guesses.joinToString { "${it.item.id} %.2f".format(it.confidence) }.ifEmpty { "nothing" })
                }
                val reading = tracker.add(guesses, now / 1000.0, interval / 1000.0)
                if (reading != LensReading.Searching) {
                    stopped.set(true)
                    main.execute { report(reading) }
                }
            }
        }
        onDispose {
            stopped.set(true)
            analysis.clearAnalyzer()
        }
    }
}

/** One thread for every reading: the recogniser takes one picture at a time. */
private val analysisThread by lazy { Executors.newSingleThreadExecutor { Thread(it, "sort").apply { isDaemon = true } } }

/** The pixels inside the drawn frame, given a preview of [view] size that fills its view from the centre. */
private fun ImageProxy.framed(view: IntSize): IntArray {
    val rotation = imageInfo.rotationDegrees
    val turned = rotation % 180 != 0
    val across = if (turned) height else width
    val down = if (turned) width else height
    val scale = if (view.width == 0 || view.height == 0) 1f
        else maxOf(view.width.toFloat() / across, view.height.toFloat() / down)
    val shown = if (view.width == 0 || view.height == 0) minOf(across, down) else minOf(view.width, view.height)
    val plane = planes[0]
    return centreSquare(plane.buffer, plane.rowStride, width, height, (shown * FRAME_SHARE / scale).toInt(), rotation)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun LookupSheet(council: Council, dismiss: () -> Unit) {
    val assets = LocalContext.current.assets
    val catalog by produceState<Catalog?>(null, assets) {
        value = withContext(Dispatchers.IO) {
            assets.open("catalog.json").bufferedReader().use { Catalog.load(it.readText()) }
        }
    }
    var query by rememberSaveable { mutableStateOf("") }
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    ModalBottomSheet(
        onDismissRequest = dismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = MaterialTheme.colorScheme.surface
    ) {
        val loaded = catalog
        if (loaded == null) {
            CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally).padding(32.dp))
            return@ModalBottomSheet
        }
        val results = remember(loaded, query) { loaded.search(query) }
        val item = results.firstOrNull { it.id == selected }
        if (item == null) {
            Column(Modifier.fillMaxHeight(.85f).padding(horizontal = 20.dp)) {
                GuideLabel(council.name)
                OutlinedTextField(
                    query, { query = it }, singleLine = true,
                    modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp),
                    leadingIcon = { Icon(Icons.Default.Search, null) },
                    label = { Text("Find it in the guide") }, shape = RoundedCornerShape(28.dp)
                )
                if (results.isEmpty()) Text("No matches. Try another name or material.")
                key(query) {
                    LazyColumn {
                        items(results, key = { it.id }) { result ->
                            Text(
                                result.name, Modifier.fillMaxWidth().clickable { selected = result.id }
                                    .padding(16.dp),
                                style = MaterialTheme.typography.titleMedium
                            )
                            HorizontalDivider()
                        }
                    }
                }
            }
        } else {
            Column(
                Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 26.dp, end = 26.dp, bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                GuideLabel(item.name)
                Outcome(loaded, item, council)
                Button(onClick = { selected = null }, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)) {
                    Text("Back to search")
                }
            }
        }
    }
}

/** Which bin each part of a thing goes in, after any question that decides it. */
@Composable
private fun Outcome(catalog: Catalog, item: LensItem, council: Council) {
    var answers by remember(item) { mutableStateOf(emptyMap<String, Boolean>()) }
    when (val outcome = catalog.outcome(item, council, answers)) {
        is LensQuestion -> {
            Text(outcome.text, style = MaterialTheme.typography.headlineMedium)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                listOf(true, false).forEach { answer ->
                    Button(
                        onClick = { answers = answers + (outcome.id to answer) },
                        modifier = Modifier.weight(1f)
                    ) { Text(if (answer) "Yes" else "No") }
                }
            }
        }
        is LensVerdict -> Verdict(outcome)
    }
}

@Composable
private fun Verdict(verdict: LensVerdict) {
    var showRules by remember { mutableStateOf(false) }
    verdict.parts.forEachIndexed { index, part ->
        val bin = part.bin
        val destination = bin?.let { "${it.displayName} bin" } ?: "No kerbside bin"
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                if (verdict.parts.size > 1) {
                    Text(part.name, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Text(
                    destination,
                    style = if (index == 0) MaterialTheme.typography.headlineLarge else MaterialTheme.typography.titleLarge,
                    color = bin?.let { Color(it.lidDeep(isSystemInDarkTheme())) } ?: MaterialTheme.colorScheme.onSurface,
                    fontWeight = FontWeight.Medium
                )
                Text(part.instruction, Modifier.padding(top = 8.dp))
            }
            if (bin != null && index == 0) {
                BinProp(bin, Modifier.size(104.dp, 144.dp).graphicsLayer { scaleX = 1.38f; scaleY = 1.38f })
            }
        }
        part.dropOff?.let { GuideLink(it.name, it.link) }
        part.alternative?.let { GuideLink("Or try ${it.name}", it.link) }
        if (showRules) {
            Text(part.rule, color = MaterialTheme.colorScheme.onSurfaceVariant)
            GuideLink(part.sourceTitle, part.sourceUrl)
        }
        HorizontalDivider()
    }
    TextButton(onClick = { showRules = !showRules }) {
        Text(if (showRules) "Hide the rule" else "See the rule")
    }
}
