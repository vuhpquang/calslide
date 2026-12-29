package com.vuhpquang.calslide.core

import kotlin.math.abs
import kotlin.math.exp

/** A critically damped approach, integrated exactly, so any frame rate gives the same motion. */
class Spring(value: Double) {
    var value = value
        private set
    var target = value
    private var velocity = 0.0

    val settled: Boolean get() = value == target && velocity == 0.0

    fun snap(to: Double) {
        value = to
        target = to
        velocity = 0.0
    }

    /** Shifts value and target together (the span moved under a resting finger). */
    fun shift(by: Double) {
        value += by
        target += by
    }

    fun step(dt: Double, omega: Double = OMEGA, epsilon: Double = 1e-3) {
        val e = exp(-omega * dt)
        val x = value - target
        val c = velocity + omega * x
        val nx = (x + c * dt) * e
        val nv = (velocity - omega * c * dt) * e
        if (abs(nx) < epsilon && abs(nv) < epsilon * omega) {
            value = target
            velocity = 0.0
        } else {
            value = target + nx
            velocity = nv
        }
    }

    companion object {
        /** 98 % settled after 0.2 s, like the Mac (`Theme.Motion`: settleRatio / slideResponse). */
        const val OMEGA = 5.83 / 0.2
    }
}
