package com.omnireader.feature.ui.settings

import android.content.Context
import com.omnireader.core.model.ReaderUxHelpers
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale

/**
 * Computes and clears temporary disk cache directories (`cacheDir` and `filesDir/online_cache`)
 * off the UI main thread (`Dispatchers.IO`).
 */
object AppCacheManager {
    private fun cacheDirs(context: Context): List<Pair<String, File>> = listOf(
        "cache" to context.cacheDir,
        "online_cache" to File(context.filesDir, "online_cache"),
    ).filter { (rel, _) -> !ReaderUxHelpers.isProtectedFromCacheClear(rel) }

    suspend fun computeCacheSizeBytes(context: Context): Long = withContext(Dispatchers.IO) {
        cacheDirs(context).sumOf { (_, dir) -> dirSize(dir) }
    }

    suspend fun clearAllCache(context: Context): Long = withContext(Dispatchers.IO) {
        val dirs = cacheDirs(context)
        val before = dirs.sumOf { (_, dir) -> dirSize(dir) }
        for ((relPrefix, dir) in dirs) {
            if (dir.exists() && dir.isDirectory) {
                dir.listFiles()?.forEach { child ->
                    if (!ReaderUxHelpers.isProtectedFromCacheClear("$relPrefix/${child.name}")) {
                        runCatching { child.deleteRecursively() }
                    }
                }
            }
        }
        val after = dirs.sumOf { (_, dir) -> dirSize(dir) }
        (before - after).coerceAtLeast(0L)
    }

    fun formatBytes(bytes: Long): String {
        val safe = bytes.coerceAtLeast(0L)
        return when {
            safe < 1024L -> "$safe B"
            safe < 1024L * 1024L -> String.format(Locale.US, "%.1f KB", safe / 1024.0)
            safe < 1024L * 1024L * 1024L -> String.format(Locale.US, "%.1f MB", safe / (1024.0 * 1024.0))
            else -> String.format(Locale.US, "%.2f GB", safe / (1024.0 * 1024.0 * 1024.0))
        }
    }

    private fun dirSize(file: File): Long {
        if (!file.exists()) return 0L
        if (file.isFile) return file.length().coerceAtLeast(0L)
        var total = 0L
        file.listFiles()?.forEach { child ->
            total += dirSize(child)
        }
        return total
    }
}
