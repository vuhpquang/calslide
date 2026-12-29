package com.vuhpquang.calslide.core

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PalmGuardTest {
    private val guard = PalmGuard()

    @Test fun fingersWorkWithoutAPen() {
        assertFalse(guard.ignoresTouch(0))
        guard.penLeft(10)
        assertFalse("a pen that never came can't leave", guard.ignoresTouch(20))
    }

    @Test fun aPalmDoesNotCountWhileThePenIsNear() {
        guard.penSeen(1000)
        assertTrue(guard.ignoresTouch(1000))
        guard.penSeen(3000)
        assertTrue(guard.ignoresTouch(5000))
    }

    @Test fun fingersWorkAgainOnceTheHandIsGone() {
        guard.penSeen(1000)
        guard.penLeft(2000)
        assertTrue("the hand lifts after the pen", guard.ignoresTouch(2100))
        assertFalse(guard.ignoresTouch(2000 + PalmGuard.AFTER))
    }

    @Test fun aLiftThatTurnsIntoAHoverKeepsThePenNear() {
        guard.penSeen(1000)
        guard.penLeft(1500)
        guard.penSeen(1510)
        assertTrue(guard.ignoresTouch(3000))
    }

    @Test fun aMissedLeavingDoesNotLockFingersOut() {
        guard.penSeen(1000)
        assertFalse(guard.ignoresTouch(1000 + PalmGuard.STALE))
    }
}
