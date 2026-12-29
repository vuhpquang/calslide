package com.vuhpquang.calslide.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.max
import kotlin.math.min

class ColumnLayoutTest {
    private val span = TimeSpan(1000.0, 30.0)
    private val mac = SlideStyle(0.9, 260.0, 0.6)

    private fun cols(s: TimeSpan, focus: Double?, progress: Double, width: Double = 1200.0, style: SlideStyle = mac) =
        ColumnLayout.columns(s, width, focus, progress, style)

    private fun visibleSum(c: List<Column>, s: TimeSpan) =
        c.sumOf { it.width * (min(it.day + 1.0, s.end) - max(it.day.toDouble(), s.start)) }

    @Test fun uniformWhenNoFocus() {
        val c = cols(span, null, 1.0)
        assertEquals(30, c.size)
        c.forEachIndexed { i, col ->
            assertEquals(1000 + i, col.day)
            assertEquals(40.0, col.width, 1e-9)
            assertEquals(40.0 * i, col.x, 1e-9)
        }
    }

    @Test fun widthsAlwaysSumToWidth() {
        for (width in listOf(412.0, 850.0, 1200.0)) for (f in listOf(0.2, 6.5, 12.9)) for (p in listOf(0.0, 0.3, 1.0))
            for (s in listOf(TimeSpan(1000.0, 14.0), TimeSpan(1000.4, 14.0))) {
                val c = cols(s, s.start + f, p, width, SlideStyle.forWidth(width))
                assertEquals(width, visibleSum(c, s), 0.01)
            }
    }

    @Test fun slideOpensFocusToOpenWidth() {
        val w = cols(span, 1015.5, 1.0).associate { it.day to it.width }
        assertEquals(260.0, w[1015]!!, 0.5)
        for (d in 1015 until 1019) assertTrue(w[d + 1]!! < w[d]!!)
        for (d in 1015 downTo 1012) assertTrue(w[d - 1]!! < w[d]!!)
    }

    @Test fun progressZeroIsUniform() = assertEquals(cols(span, null, 0.0), cols(span, 1015.5, 0.0))

    @Test fun noExpansionWhenAlreadyWide() {
        for (col in cols(TimeSpan(1000.0, 7.0), 1003.5, 1.0, 2100.0)) assertEquals(300.0, col.width, 1e-9)
    }

    @Test fun partialFirstDayExtendsOffLeft() {
        val c = cols(TimeSpan(1000.5, 30.0), null, 0.0)
        assertEquals(31, c.size)
        assertEquals(-(c[0].width * 0.5), c[0].x, 1e-9)
    }

    @Test fun aPhoneOpensADayWideEnoughForAnAgenda() {
        for (days in listOf(7.0, 14.0, 31.0)) {
            val s = TimeSpan(1000.0, days)
            val open = cols(s, 1003.5, 1.0, 412.0, SlideStyle.forWidth(412.0)).first { it.day == 1003 }
            assertTrue("$days days: ${open.width}", open.width > 225)
        }
    }
}
