package nz.bindaynz.app.core

data class BinGuide(
    val acceptedItems: List<String>,
    val rejectedItems: List<String>,
    val notes: List<String>,
    val sourceUrl: String,
    val videoId: String?,
    internal val nationalNotes: List<String> = notes,
)

fun BinType.guide(council: Council): BinGuide {
    val guide = guideData.getValue(this)
    if (council.id == CouncilDirectory.auckland.id) return guide
    val separateGlass = this == BinType.RECYCLING && BinType.GLASS in council.services
    return guide.copy(
        acceptedItems = if (separateGlass) guide.acceptedItems - "Glass bottles and jars" else guide.acceptedItems,
        rejectedItems = if (separateGlass) {
            listOf("Glass bottles and jars (use your glass bin)") + guide.rejectedItems
        } else guide.rejectedItems,
        notes = guide.nationalNotes,
        sourceUrl = council.website,
        videoId = null,
    )
}
