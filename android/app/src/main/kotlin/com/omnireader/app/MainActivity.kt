package com.omnireader.app

import android.os.Bundle
import android.view.KeyEvent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.windowsizeclass.ExperimentalMaterial3WindowSizeClassApi
import androidx.compose.material3.windowsizeclass.calculateWindowSizeClass
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.fragment.app.FragmentActivity
import com.omnireader.core.model.AppStatePersistenceCoordinator
import com.omnireader.core.sync.AndroidKeystoreCredentialStore
import com.omnireader.feature.ui.BookshelfStateHolder
import com.omnireader.feature.ui.OmniReaderApp
import com.omnireader.feature.ui.persistence.AndroidBookFileCleanupHandler
import com.omnireader.feature.ui.persistence.AndroidSqlitePersistenceStore
import com.omnireader.feature.ui.reader.BookImportProgress
import com.omnireader.feature.ui.reader.LocalTxtImporter
import com.omnireader.feature.ui.reader.ReaderVolumeKeyBridge
import kotlinx.coroutines.launch

class MainActivity : FragmentActivity() {
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val keyCode = event.keyCode
        if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
            when (event.action) {
                KeyEvent.ACTION_DOWN -> {
                    if (
                        ReaderVolumeKeyBridge.onVolumeKeyDown(
                            keyCode = keyCode,
                            isVolumeDown = keyCode == KeyEvent.KEYCODE_VOLUME_DOWN,
                            repeatCount = event.repeatCount,
                            eventTimeMs = event.eventTime,
                        )
                    ) {
                        return true
                    }
                }
                KeyEvent.ACTION_UP -> {
                    if (ReaderVolumeKeyBridge.onVolumeKeyUp(keyCode)) {
                        return true
                    }
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }
    @OptIn(ExperimentalMaterial3WindowSizeClassApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val windowSizeClass = calculateWindowSizeClass(this)
            val bookshelfStateHolder = remember { BookshelfStateHolder(emptyList()) }
            var importStatusMessage by remember { mutableStateOf<String?>(null) }
            var importProgress by remember { mutableStateOf<BookImportProgress?>(null) }
            val scope = rememberCoroutineScope()
            val sqliteStore = remember { AndroidSqlitePersistenceStore(applicationContext) }
            val persistenceCoordinator = remember(sqliteStore) {
                AppStatePersistenceCoordinator(
                    store = sqliteStore,
                    cleanupHandler = AndroidBookFileCleanupHandler(applicationContext),
                )
            }

            val openDocumentsLauncher = rememberLauncherForActivityResult(
                contract = ActivityResultContracts.OpenMultipleDocuments(),
            ) { uris ->
                if (uris.isNotEmpty()) {
                    scope.launch {
                        importProgress = BookImportProgress(
                            currentIndex = 1,
                            totalCount = uris.size,
                            fileName = "",
                            stage = "正在准备导入…",
                            fraction = 0.02f,
                        )
                        try {
                            val report = LocalTxtImporter.importMultipleFromUris(
                                context = applicationContext,
                                uris = uris,
                                onProgress = { progress ->
                                    importProgress = progress.copy(
                                        fraction = (progress.fraction * 0.92f).coerceIn(0.02f, 0.92f),
                                    )
                                },
                            )
                            if (report.imported.isNotEmpty()) {
                                importProgress = BookImportProgress(
                                    currentIndex = uris.size,
                                    totalCount = uris.size,
                                    fileName = report.imported.last().title,
                                    stage = "正在写入书架…",
                                    fraction = 0.96f,
                                )
                                val mergedBooks = bookshelfStateHolder.addOrUpdateImportedBooks(report.imported)
                                for (book in mergedBooks) {
                                    persistenceCoordinator.upsertBook(book, isManagedCopy = true)
                                }
                            }
                            importProgress = BookImportProgress(
                                currentIndex = uris.size,
                                totalCount = uris.size,
                                fileName = report.imported.lastOrNull()?.title.orEmpty(),
                                stage = "导入完成",
                                fraction = 1f,
                            )
                            importStatusMessage = report.buildUserMessage()
                        } finally {
                            importProgress = null
                        }
                    }
                }
            }

            val credentialStore = remember { AndroidKeystoreCredentialStore(applicationContext) }
            OmniReaderApp(
                windowWidthSizeClass = windowSizeClass.widthSizeClass,
                bookshelfStateHolder = bookshelfStateHolder,
                credentialStore = credentialStore,
                persistenceCoordinator = persistenceCoordinator,
                sqliteStoreOverride = sqliteStore,
                isDebugBuild = BuildConfig.DEBUG,
                appVersionName = BuildConfig.VERSION_NAME,
                importProgress = importProgress,
                importStatusMessage = importStatusMessage,
                onDismissImportStatus = { importStatusMessage = null },
                onImportTxtClick = {
                    openDocumentsLauncher.launch(arrayOf("*/*"))
                },
            )
        }
    }
}
