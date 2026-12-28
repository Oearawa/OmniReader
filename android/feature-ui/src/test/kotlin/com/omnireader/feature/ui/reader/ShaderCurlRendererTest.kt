package com.omnireader.feature.ui.reader

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ShaderCurlRendererTest {

    @Test
    fun apiGatingRequiresAndroid13OrHigher() {
        assertFalse(ShaderCurlMath.isSupported(31))
        assertFalse(ShaderCurlMath.isSupported(32))
        assertTrue(ShaderCurlMath.isSupported(33))
        assertTrue(ShaderCurlMath.isSupported(35))
    }

    @Test
    fun rollRadiusPeaksAtHalfProgressAndVanishesAtBoundaries() {
        val w = 1080f
        assertEquals(0f, ShaderCurlMath.computeRollRadiusPx(w, 0f), 1e-4f)
        assertEquals(0f, ShaderCurlMath.computeRollRadiusPx(w, 1f), 1e-4f)
        val mid = ShaderCurlMath.computeRollRadiusPx(w, 0.5f)
        assertEquals(w * ShaderCurlMath.DEFAULT_RADIUS_MAX, mid, 1e-3f)
        assertEquals(0f, ShaderCurlMath.computeRollRadiusPx(0f, 0.5f), 1e-4f)
    }

    @Test
    fun foldXAdvancesMonotonicallyAcrossProgressAndBowsNearBottom() {
        val w = 1080f
        val h = 2400f
        val rMid = ShaderCurlMath.computeRollRadiusPx(w, 0.5f)
        val foldStart = ShaderCurlMath.computeFoldX(w, h, h * 0.5f, 0.1f, ShaderCurlMath.computeRollRadiusPx(w, 0.1f))
        val foldMid = ShaderCurlMath.computeFoldX(w, h, h * 0.5f, 0.5f, rMid)
        val foldEnd = ShaderCurlMath.computeFoldX(w, h, h * 0.5f, 0.9f, ShaderCurlMath.computeRollRadiusPx(w, 0.9f))
        assertTrue(foldStart > foldMid)
        assertTrue(foldMid > foldEnd)

        val topFold = ShaderCurlMath.computeFoldX(w, h, 0f, 0.5f, rMid)
        val bottomFold = ShaderCurlMath.computeFoldX(w, h, h, 0.5f, rMid)
        assertTrue(topFold > bottomFold)
    }
}
