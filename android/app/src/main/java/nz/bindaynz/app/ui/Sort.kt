package nz.bindaynz.app.ui

import android.Manifest
import android.content.pm.PackageManager
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import nz.bindaynz.app.core.*

internal sealed interface Reading {
    data object Unavailable : Reading
    data object Unsure : Reading
    data class Match(val item: LensItem) : Reading
}

internal fun interface Recognizer {
    /** The frame belongs to the caller and is valid only during this call. */
    fun recognize(frame: ImageProxy): Reading
}

// The iOS Core ML model cannot run on Android. Never infer an item from the sample profile.
private val unavailableRecognizer = Recognizer { Reading.Unavailable }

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
    var reading by remember { mutableStateOf<Reading>(Reading.Unavailable) }
    var lookup by rememberSaveable { mutableStateOf(false) }
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        preview = it
        denied = !it
    }
    val retry: () -> Unit = {
        if (preview && !cameraError && reading == Reading.Unavailable) {
            Toast.makeText(context, "Camera recognition is not available yet.", Toast.LENGTH_SHORT).show()
        }
        cameraError = false
        attempt++
        if (permitted()) preview = true else request.launch(Manifest.permission.CAMERA)
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(Color(0xFF26190F))) {
        val panelHeight = maxHeight * .72f
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                if (preview && !cameraError && !lookup) {
                    Viewfinder(attempt, unavailableRecognizer, { cameraError = true }) {
                        reading = it
                        if (it is Reading.Match) lookup = true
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
                Column(Modifier.verticalScroll(rememberScrollState()).padding(26.dp)) {
                    GuideLabel("Sort · No match")
                    Text(
                        "Not sure", Modifier.padding(top = 6.dp, bottom = 14.dp),
                        style = MaterialTheme.typography.displayMedium, fontWeight = FontWeight.Medium,
                        letterSpacing = (-1.7).sp
                    )
                    val message = when {
                        denied -> "Camera access is off. You can still look up an item in the guide."
                        cameraError -> "Camera preview unavailable. You can still search the guide."
                        reading == Reading.Unavailable ->
                            "Camera recognition is not available yet. Search the guide by name to check where an item goes."
                        else -> "Try another angle with just one item in the frame."
                    }
                    Text(
                        message, Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Spacer(Modifier.height(28.dp))
                    Button(
                        onClick = retry, modifier = Modifier.fillMaxWidth().heightIn(min = 60.dp),
                        shapes = ButtonDefaults.shapes()
                    ) {
                        Icon(if (preview) Icons.Default.Refresh else Icons.Default.CameraAlt, null)
                        Spacer(Modifier.width(10.dp))
                        Text(if (preview) "Look again" else "Open camera preview", style = MaterialTheme.typography.titleMedium)
                    }
                    TextButton(onClick = { lookup = true }, modifier = Modifier.fillMaxWidth().padding(top = 8.dp)) {
                        Icon(Icons.Default.Search, null)
                        Spacer(Modifier.width(8.dp))
                        Text("Find it in the guide", style = MaterialTheme.typography.titleMedium)
                    }
                }
            }
        }
    }
    if (lookup) LookupSheet(council, (reading as? Reading.Match)?.item) {
        lookup = false
        reading = Reading.Unavailable
    }
}

@Composable
private fun Viewfinder(attempt: Int, recognizer: Recognizer, onError: () -> Unit, onReading: (Reading) -> Unit) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val view = remember(context) {
        PreviewView(context).apply { implementationMode = PreviewView.ImplementationMode.COMPATIBLE }
    }
    AndroidView(factory = { view }, modifier = Modifier.fillMaxSize())
    val analysis = remember(owner, view) {
        ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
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
    DisposableEffect(analysis, attempt, recognizer) {
        // One frame per attempt. The unavailable recognizer never reads the frame's pixels.
        analysis.setAnalyzer(ContextCompat.getMainExecutor(context)) { frame ->
            try {
                onReading(recognizer.recognize(frame))
            } finally {
                frame.close()
                analysis.clearAnalyzer()
            }
        }
        onDispose { analysis.clearAnalyzer() }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun LookupSheet(council: Council, initial: LensItem? = null, dismiss: () -> Unit) {
    val assets = LocalContext.current.assets
    val catalog by produceState<Catalog?>(null, assets) {
        value = withContext(Dispatchers.IO) {
            assets.open("catalog.json").bufferedReader().use { Catalog.load(it.readText()) }
        }
    }
    var query by rememberSaveable { mutableStateOf("") }
    var selected by rememberSaveable { mutableStateOf(initial?.id) }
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
            var answers by remember(item) { mutableStateOf(emptyMap<String, Boolean>()) }
            Column(
                Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 26.dp, end = 26.dp, bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                GuideLabel(item.name)
                when (val outcome = loaded.outcome(item, council, answers)) {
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
                Button(onClick = { selected = null }, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)) {
                    Text("Back to search")
                }
            }
        }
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
