package nz.bindaynz.app.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

data class LensItem(val id: String, val name: String)
data class LensDropOff(val id: String, val name: String, val link: String?)
data class LensPart(
    val id: String,
    val name: String,
    val bin: BinType?,
    val dropOff: LensDropOff?,
    val alternative: LensDropOff?,
    val instruction: String,
    val rule: String,
    val sourceTitle: String,
    val sourceUrl: String?,
)

sealed interface LensOutcome
data class LensQuestion(val id: String, val text: String) : LensOutcome
data class LensVerdict(val item: LensItem, val parts: List<LensPart>) : LensOutcome

/** Loaded from the bundled LensCore catalogue. Recognition prompts and labels are unused. */
class Catalog private constructor(private val file: CatalogFile, private val language: String) {
    companion object {
        private val decoder = Json { ignoreUnknownKeys = true }
        fun load(json: String, language: String = "en"): Catalog =
            Catalog(decoder.decodeFromString<CatalogFile>(json), language)
    }

    private fun text(key: String): String {
        val values = file.text.getValue(key)
        return values[language] ?: values.getValue("en")
    }

    private val items = file.items.associateBy { it.id }
    private val questions = file.questions.associate { it.id to LensQuestion(it.id, text(it.text)) }
    private val sources = file.sources.associateBy { it.id }
    private val drops = file.dropOffs.associate { it.id to LensDropOff(it.id, text(it.name), it.link) }

    private fun translations(key: String) = listOf(language, "en").distinct().mapNotNull {
        file.text.getValue(key)[it]
    }

    private val index = file.items.map { row ->
        SearchEntry(
            LensItem(row.id, text(row.name)),
            translations(row.name).map { it.folded() },
            translations(row.search).flatMap { it.split(',', '，', '、', ';', '；') }
                .map { it.folded() }.filter { it.isNotEmpty() },
        )
    }

    /** Stable sort retains the catalogue's original order on ties. */
    fun search(query: String): List<LensItem> {
        val needle = query.folded()
        if (needle.isEmpty()) return index.map { it.item }
        return index.mapNotNull { entry -> entry.rank(needle)?.let { it to entry.item } }
            .sortedBy { it.first }.map { it.second }
    }

    fun outcome(
        item: LensItem,
        council: Council,
        answers: Map<String, Boolean> = emptyMap(),
    ): LensOutcome {
        val row = items[item.id]
        if (row == null) {
            val fallback = file.fallbacks.missing
            val source = sources.getValue("app-guide")
            val instruction = text(fallback.action)
            val part = LensPart("main", item.name, null, drops.getValue("council"), null,
                instruction, instruction, text(source.title), source.url)
            return LensVerdict(item, listOf(part))
        }
        var node = row.outcome
        while (true) {
            val question = node.ask ?: break
            val answer = answers[question] ?: return questions.getValue(question)
            node = requireNotNull(if (answer) node.yes else node.no)
        }
        return LensVerdict(item, requireNotNull(node.parts).map { resolve(it, item, council.services) })
    }

    private fun resolve(row: PartRow, item: LensItem, services: List<BinType>): LensPart {
        var fallback: Fallback? = null
        var bin = when (row.bin) {
            "glass" -> if (BinType.GLASS in services) BinType.GLASS else BinType.RECYCLING
            "recycling" -> BinType.RECYCLING
            "rubbish" -> BinType.RUBBISH
            "food" -> when {
                BinType.FOOD_SCRAPS in services -> BinType.FOOD_SCRAPS
                BinType.ORGANICS in services -> BinType.ORGANICS
                else -> {
                    fallback = file.fallbacks.food
                    BinType.RUBBISH
                }
            }
            "garden" -> when {
                BinType.GARDEN_WASTE in services -> BinType.GARDEN_WASTE
                BinType.ORGANICS in services -> BinType.ORGANICS
                else -> {
                    fallback = file.fallbacks.garden
                    null
                }
            }
            "none" -> null
            else -> error("Unknown catalogue stream ${row.bin}")
        }
        if (bin != null && bin !in services) {
            bin = null
            fallback = file.fallbacks.missing
        }
        val source = sources.getValue((fallback?.sources ?: row.sources).first())
        val drop = fallback?.dropOff ?: row.dropOff
        return LensPart(
            id = row.id,
            name = row.name?.let(::text) ?: item.name,
            bin = bin,
            dropOff = if (bin == null) drops.getValue(drop ?: "council") else null,
            alternative = row.alternative?.let { drops.getValue(it) },
            instruction = text(fallback?.action ?: row.action),
            rule = text(fallback?.rule ?: row.rule),
            sourceTitle = text(source.title),
            sourceUrl = source.url,
        )
    }
}

private class SearchEntry(val item: LensItem, val names: List<String>, val terms: List<String>) {
    private val words = names.flatMap { it.split(' ', '-', '(') }
    private val termWords = terms.flatMap { it.split(' ', '-', '(') }
    fun rank(query: String): Int? = when {
        names.any { it.startsWith(query) } -> 0
        words.any { it.startsWith(query) } -> 1
        terms.any { it.startsWith(query) } || termWords.any { it.startsWith(query) } -> 2
        names.any { query in it } -> 3
        terms.any { query in it } -> 4
        else -> null
    }
}

@Serializable
private data class CatalogFile(
    val text: Map<String, Map<String, String>>,
    val items: List<ItemRow>,
    val questions: List<QuestionRow>,
    val sources: List<SourceRow>,
    val dropOffs: List<DropOffRow>,
    val fallbacks: Fallbacks,
)

@Serializable
private data class ItemRow(val id: String, val name: String, val search: String, val outcome: OutcomeNode)

@Serializable
private data class QuestionRow(val id: String, val text: String)

@Serializable
private data class SourceRow(val id: String, val title: String, val url: String? = null)

@Serializable
private data class DropOffRow(val id: String, val name: String, val link: String? = null)

@Serializable
private data class Fallbacks(val food: Fallback, val garden: Fallback, val missing: Fallback)

@Serializable
private data class Fallback(
    @SerialName("do") val action: String,
    val rule: String? = null,
    val sources: List<String>? = null,
    val dropOff: String? = null,
)

@Serializable
private data class OutcomeNode(
    val ask: String? = null,
    val yes: OutcomeNode? = null,
    val no: OutcomeNode? = null,
    val parts: List<PartRow>? = null,
)

@Serializable
private data class PartRow(
    val id: String,
    val name: String? = null,
    val bin: String,
    @SerialName("do") val action: String,
    val rule: String,
    val sources: List<String>,
    val dropOff: String? = null,
    val alternative: String? = null,
)
