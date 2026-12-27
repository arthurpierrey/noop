package com.noop.ui

import kotlin.math.abs

/**
 * Which way a change reads once it has been formatted: 1 up, -1 down, 0 unchanged. A chip takes its
 * sign, arrow and colour from this rather than from the raw difference, so a move too small to print
 * is not shown as "−0" in the colour of a decline. [format] renders a magnitude exactly as the chip
 * prints it. Twin of Swift `ChangeDirection`.
 */
internal fun changeSign(delta: Double, format: (Double) -> String): Int = when {
    delta == 0.0 || !delta.isFinite() || format(abs(delta)) == format(0.0) -> 0
    delta > 0 -> 1
    else -> -1
}
