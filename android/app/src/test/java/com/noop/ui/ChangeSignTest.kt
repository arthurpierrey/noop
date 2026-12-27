package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test
import kotlin.math.roundToInt

/** Twin of the Swift ChangeDirectionTests: sign and colour follow the printed figure. */
class ChangeSignTest {

    private val whole: (Double) -> String = { "${it.roundToInt()}" }

    @Test fun aMoveThatPrintsAsZeroIsUnchanged() {
        listOf(0.0, -0.0, -0.3, 0.3, Double.NaN).forEach { assertEquals(0, changeSign(it, whole)) }
    }

    @Test fun aPrintableMoveKeepsItsSign() {
        assertEquals(-1, changeSign(-2.0, whole))
        assertEquals(1, changeSign(2.0, whole))
    }
}
