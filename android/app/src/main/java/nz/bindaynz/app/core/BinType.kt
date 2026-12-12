package nz.bindaynz.app.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** ARGB values. Keep physical lid colours fixed and use lidDeep for readable text. */
@Serializable
enum class BinType(
    val displayName: String,
    val icon: String,
    val lidTone: Long,
    private val dayTint: Long,
    private val nightTint: Long,
    private val dayText: Long,
    private val nightText: Long,
) {
    @SerialName("rubbish")
    RUBBISH("Rubbish", "🔴", 0xFFC4573F, 0xFFF8DDD5, 0xFF3B221C, 0xFF8A3322, 0xFFE8A090),
    @SerialName("recycling")
    RECYCLING("Recycling", "🟡", 0xFFD9A441, 0xFFF6E6BC, 0xFF3A2F15, 0xFF6E4F0C, 0xFFE6C67A),
    @SerialName("glass")
    GLASS("Glass", "🔵", 0xFF5A80A8, 0xFFD9E3F0, 0xFF1F2A38, 0xFF2C4A6E, 0xFF9FB8D6),
    @SerialName("foodScraps")
    FOOD_SCRAPS("Food Scraps", "🟢", 0xFF6E9A5B, 0xFFDCE8D2, 0xFF22301E, 0xFF2F5A2B, 0xFFA9C79A),
    @SerialName("gardenWaste")
    GARDEN_WASTE("Garden Waste", "🌿", 0xFF93A24E, 0xFFE6E9CF, 0xFF2E3119, 0xFF4F5A14, 0xFFCBD38A),
    @SerialName("organics")
    ORGANICS("Food and Garden Waste", "🟢", 0xFF6E9A5B, 0xFFDCE8D2, 0xFF22301E, 0xFF2F5A2B, 0xFFA9C79A),
    @SerialName("inorganic")
    INORGANIC("Inorganic Collection", "📦", 0xFFC98B4A, 0xFFF3E2CF, 0xFF3A2A18, 0xFF7A4E1C, 0xFFE6B985);

    fun lidTint(dark: Boolean) = if (dark) nightTint else dayTint
    fun lidDeep(dark: Boolean) = if (dark) nightText else dayText
}
