package vn.tando.tando

import org.junit.Assert.*
import org.junit.Test
import java.nio.file.Files

class OrderExportContractTest {
    @Test fun cleanupRetainsRecentExportsAndLeavesOtherCachesAlone() {
        val cache = Files.createTempDirectory("tando-export-test").toFile()
        try {
            val now = 2000000000000L
            val ttl = 24L * 60 * 60 * 1000
            val root = java.io.File(cache, "tando_exports").apply { check(mkdir()) }
            val expired = java.io.File(root, "expired").apply { check(mkdir()) }
            val recent = java.io.File(root, "recent").apply { check(mkdir()) }
            val other = java.io.File(cache, "other-cache").apply { check(mkdir()) }
            for (folder in listOf(expired, recent, other)) {
                java.io.File(folder, "fixture.png").writeText("synthetic")
            }
            check(expired.setLastModified(now - ttl - 10000))
            check(recent.setLastModified(now - ttl + 10000))
            check(other.setLastModified(now - ttl - 10000))
            OrderExport.pruneExpired(cache, now)
            assertFalse(expired.exists())
            assertTrue(java.io.File(recent, "fixture.png").isFile)
            assertTrue(java.io.File(other, "fixture.png").isFile)
            OrderExport.pruneExpired(cache, now + 20000)
            assertFalse(recent.exists())
        } finally { cache.deleteRecursively() }
    }

    @Test fun formatIsBoundToApplicationIdentity() {
        assertTrue(OrderExport.allowedFormat("vn.tando.sales", "png"))
        assertTrue(OrderExport.allowedFormat("vn.tando.sales", "pdf"))
        assertTrue(OrderExport.allowedFormat("vn.tando.order", "png"))
        assertFalse(OrderExport.allowedFormat("vn.tando.order", "pdf"))
        for (format in listOf(null, "", "PNG", "txt", "../pdf")) {
            assertFalse(OrderExport.allowedFormat("vn.tando.sales", format))
            assertFalse(OrderExport.allowedFormat("vn.tando.order", format))
        }
        assertFalse(OrderExport.allowedFormat("unknown", "png"))
    }
}
