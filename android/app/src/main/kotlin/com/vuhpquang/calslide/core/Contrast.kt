package com.vuhpquang.calslide.core

import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/** WCAG contrast between opaque ARGB colours, and colours moved until they reach it. */
object Contrast {
    private const val WHITE = 0xFFFFFFFF.toInt()
    /** As dark as it takes for either this or white to reach 4.5:1 on any colour. */
    private const val INK = 0xFF050505.toInt()

    fun ratio(a: Int, b: Int): Double {
        val x = luminance(a)
        val y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /** White or near-black, whichever reads better on [color]. */
    fun on(color: Int): Int = if (ratio(WHITE, color) >= ratio(INK, color)) WHITE else INK

    /** [color] darker or [lighter], same hue and saturation, just until it reaches [target] on [base]. */
    fun reach(target: Double, color: Int, base: Int, lighter: Boolean): Int {
        if (ratio(color, base) >= target) return color
        val (h, s, l) = hsl(color)
        val steps = generateSequence(l) { it + if (lighter) 0.01 else -0.01 }.drop(1).takeWhile { it > 0 && it < 1 }
        return steps.map { argb(h, s, it) }.firstOrNull { ratio(it, base) >= target } ?: if (lighter) WHITE else INK
    }

    private fun channel(color: Int, shift: Int): Double = ((color shr shift) and 0xFF) / 255.0

    private fun luminance(color: Int): Double {
        fun linear(v: Double) = if (v <= 0.03928) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
        return 0.2126 * linear(channel(color, 16)) + 0.7152 * linear(channel(color, 8)) + 0.0722 * linear(channel(color, 0))
    }

    /** Hue, saturation and lightness, each 0…1. */
    private fun hsl(color: Int): Triple<Double, Double, Double> {
        val r = channel(color, 16)
        val g = channel(color, 8)
        val b = channel(color, 0)
        val hi = maxOf(r, g, b)
        val lo = minOf(r, g, b)
        val l = (hi + lo) / 2
        val d = hi - lo
        if (d == 0.0) return Triple(0.0, 0.0, l)
        val h = when (hi) {
            r -> (g - b) / d + (if (g < b) 6 else 0)
            g -> (b - r) / d + 2
            else -> (r - g) / d + 4
        }
        return Triple(h / 6, if (l > 0.5) d / (2 - hi - lo) else d / (hi + lo), l)
    }

    private fun argb(h: Double, s: Double, l: Double): Int {
        val q = if (l < 0.5) l * (1 + s) else l + s - l * s
        val p = 2 * l - q
        fun part(turn: Double): Int {
            val t = (turn + 1) % 1
            val v = when {
                t < 1 / 6.0 -> p + (q - p) * 6 * t
                t < 1 / 2.0 -> q
                t < 2 / 3.0 -> p + (q - p) * (2 / 3.0 - t) * 6
                else -> p
            }
            return (v * 255).roundToInt().coerceIn(0, 255)
        }
        return (0xFF shl 24) or (part(h + 1 / 3.0) shl 16) or (part(h) shl 8) or part(h - 1 / 3.0)
    }
}
