package vn.tando.tando

import org.junit.Assert.*
import org.junit.Test

class OrderExportContractTest {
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
