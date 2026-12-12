package nz.bindaynz.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CatalogTest {
    private val auckland = CouncilDirectory.auckland
    private val hamilton = requireNotNull(CouncilDirectory.find("hamilton-city-council"))

    private fun verdict(query: String, council: Council) =
        catalog.outcome(catalog.search(query).first(), council) as LensVerdict

    @Test fun glassJarAndLidFollowLocalGuide() {
        val item = catalog.search("  GLASS Jār ").first()
        assertEquals("glass-jar", item.id)
        assertEquals(item, catalog.search("jam jar").first())
        val (jar, lid) = verdict("glass jar", hamilton).parts
        assertEquals(BinType.GLASS, jar.bin)
        assertEquals("lid", lid.id)
        assertEquals(BinType.RUBBISH, lid.bin)
        assertEquals("caps-lids", lid.alternative?.id)
        assertTrue(lid.rule.isNotBlank() && lid.sourceTitle.isNotBlank())
        assertEquals(BinType.RECYCLING, verdict("glass jar", auckland).parts.first().bin)
        assertTrue("Glass bottles and jars" in BinType.RECYCLING.guide(auckland).acceptedItems)
        assertTrue("Glass bottles and jars" !in BinType.RECYCLING.guide(hamilton).acceptedItems)
    }

    @Test fun askBeforeResolvingCleaningBottle() {
        val item = catalog.search("Cleaning product bottle").first()
        fun result(vararg answers: Pair<String, Boolean>) = catalog.outcome(item, auckland, mapOf(*answers))
        assertEquals("hazard", (result() as LensQuestion).id)
        val hazardous = (result("hazard" to true) as LensVerdict).parts.single()
        assertNull(hazardous.bin)
        assertEquals("hazardous", hazardous.dropOff?.id)
        assertEquals("resin", (result("hazard" to false) as LensQuestion).id)
        val safe = result("hazard" to false, "resin" to true) as LensVerdict
        assertEquals(BinType.RECYCLING, safe.parts.first().bin)
    }

    @Test fun organicFallbacksDependOnAvailableServices() {
        val noFood = CouncilDirectory.all.first { it.services == listOf(BinType.RUBBISH, BinType.RECYCLING) }
        val combined = CouncilDirectory.all.first { BinType.ORGANICS in it.services }
        assertEquals(BinType.ORGANICS, verdict("banana skin", combined).parts.single().bin)
        assertEquals(BinType.RUBBISH, verdict("banana skin", noFood).parts.single().bin)
        assertEquals(BinType.FOOD_SCRAPS, verdict("banana skin", auckland).parts.single().bin)
        assertEquals("council", verdict("grass clippings", noFood).parts.single().dropOff?.id)
    }

    @Test fun directoryIncludesLocalitiesAndAllCouncils() {
        assertEquals(67, CouncilDirectory.all.map { it.id }.distinct().size)
        assertEquals(hamilton, CouncilDirectory.search("Kirikiriroa").single())
        assertEquals("Whangārei District Council", CouncilDirectory.search("whangarei").single().name)
    }

    companion object {
        private val catalog by lazy {
            requireNotNull(CatalogTest::class.java.getResourceAsStream("/catalog.json"))
                .bufferedReader().use { Catalog.load(it.readText()) }
        }
    }
}
