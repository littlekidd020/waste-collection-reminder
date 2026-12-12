package nz.bindaynz.app.core

import java.text.Normalizer

enum class AnniversaryDay {
    AUCKLAND, WELLINGTON, NELSON, TARANAKI, OTAGO, SOUTHLAND, SOUTH_CANTERBURY,
    HAWKES_BAY, MARLBOROUGH, CANTERBURY, CHATHAM_ISLANDS, WESTLAND,
}

data class HolidayPolicy(val appliesAutomatically: Boolean, val sourceUrl: String)

data class Council(
    val id: String,
    val name: String,
    val region: String,
    val anniversary: AnniversaryDay,
    val website: String,
    val collectionDayUrl: String = website,
    val services: List<BinType>,
    val matchTerms: List<String>,
    val phone: String? = null,
    val holidayPolicy: HolidayPolicy = HolidayPolicy(false, collectionDayUrl),
    val timeZoneIdentifier: String = "Pacific/Auckland",
)

internal fun String.folded(): String =
    Normalizer.normalize(trim().lowercase(), Normalizer.Form.NFKD)
        .filterNot { it.category == CharCategory.NON_SPACING_MARK }

object CouncilDirectory {
    val all = councilData
    private val byId = all.associateBy { it.id }
    val auckland = byId.getValue("auckland-council")
    fun find(id: String?): Council? = id?.let { byId[it] }

    fun search(query: String): List<Council> {
        val needle = query.folded()
        if (needle.isEmpty()) return all
        return all.filter { council ->
            needle in council.name.folded() || needle in council.region.folded() ||
                council.matchTerms.any { needle in it.folded() }
        }
    }
}
