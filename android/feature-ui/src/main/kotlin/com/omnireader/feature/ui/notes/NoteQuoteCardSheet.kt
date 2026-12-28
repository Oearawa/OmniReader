package com.omnireader.feature.ui.notes

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.core.model.AnnotationColor
import com.omnireader.core.model.HighlightNoteRecord
import com.omnireader.core.model.normalizeHighlightTags
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.weReadAccentSoftBg
import java.io.File
import java.io.FileOutputStream

private data class QuoteCardTheme(
    val id: String,
    val label: String,
    val bgColor: Color,
    val cardBorder: Color,
    val primaryText: Color,
    val secondaryText: Color,
    val thoughtBg: Color,
)

private val QUOTE_CARD_THEMES = listOf(
    QuoteCardTheme(
        id = "paper",
        label = "宣纸",
        bgColor = Color(0xFFFAF6EE),
        cardBorder = Color(0xFFE7DEC9),
        primaryText = Color(0xFF2B2620),
        secondaryText = Color(0xFF7B7062),
        thoughtBg = Color(0xFFF1E9D8),
    ),
    QuoteCardTheme(
        id = "ink",
        label = "暗夜",
        bgColor = Color(0xFF181A1F),
        cardBorder = Color(0xFF2D313B),
        primaryText = Color(0xFFEAECEF),
        secondaryText = Color(0xFF939AA8),
        thoughtBg = Color(0xFF232730),
    ),
    QuoteCardTheme(
        id = "celadon",
        label = "青瓷",
        bgColor = Color(0xFFEDF5F0),
        cardBorder = Color(0xFFCDE1D4),
        primaryText = Color(0xFF1E3228),
        secondaryText = Color(0xFF5D786A),
        thoughtBg = Color(0xFFDFECE4),
    ),
    QuoteCardTheme(
        id = "amber",
        label = "琥珀",
        bgColor = Color(0xFFFDF2E9),
        cardBorder = Color(0xFFF2D7C0),
        primaryText = Color(0xFF3A2618),
        secondaryText = Color(0xFF8C6950),
        thoughtBg = Color(0xFFF6E4D4),
    ),
)

internal fun formatQuoteShareText(
    note: HighlightNoteRecord,
    bookTitle: String,
    bookAuthor: String,
): String {
    val sb = StringBuilder()
    sb.append("「").append(note.quoteText.trim()).append("」")
    val thought = note.noteText.trim()
    if (thought.isNotEmpty()) {
        sb.append("\n\n想法：").append(thought)
    }
    val tags = normalizeHighlightTags(note.tags)
    if (tags.isNotEmpty()) {
        sb.append("\n").append(tags.joinToString(" ") { "#$it" })
    }
    sb.append("\n\n——《").append(bookTitle.ifBlank { "未命名书籍" }).append("》")
    if (bookAuthor.isNotBlank()) {
        sb.append(" · ").append(bookAuthor.trim())
    }
    if (note.chapterTitle.isNotBlank()) {
        sb.append(" · ").append(note.chapterTitle.trim())
    }
    return sb.toString()
}

private fun saveQuoteCardPng(
    context: Context,
    note: HighlightNoteRecord,
    bookTitle: String,
    bookAuthor: String,
    theme: QuoteCardTheme,
    accentColor: Color,
): String {
    val widthPx = 1080
    val padH = 88f
    val padV = 96f
    val contentWidth = (widthPx - padH * 2).toInt()

    val quotePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        color = theme.primaryText.toArgb()
        textSize = 44f
        typeface = Typeface.SERIF
    }
    val thoughtPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        color = theme.primaryText.toArgb()
        textSize = 34f
        typeface = Typeface.SANS_SERIF
    }
    val metaPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        color = theme.secondaryText.toArgb()
        textSize = 28f
        typeface = Typeface.SANS_SERIF
    }
    val markPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = accentColor.toArgb()
        textSize = 112f
        typeface = Typeface.SERIF
    }

    val quoteText = note.quoteText.trim()
    val quoteLayout = StaticLayout.Builder
        .obtain(quoteText, 0, quoteText.length, quotePaint, contentWidth - 28)
        .setAlignment(Layout.Alignment.ALIGN_NORMAL)
        .setLineSpacing(16f, 1.0f)
        .build()

    val thoughtText = note.noteText.trim()
    val thoughtLayout = if (thoughtText.isNotEmpty()) {
        val label = "想法：$thoughtText"
        StaticLayout.Builder
            .obtain(label, 0, label.length, thoughtPaint, contentWidth - 48)
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setLineSpacing(12f, 1.0f)
            .build()
    } else {
        null
    }

    val tags = normalizeHighlightTags(note.tags)
    val tagsLine = if (tags.isNotEmpty()) tags.joinToString("  ") { "#$it" } else ""

    var totalH = padV + 92f + quoteLayout.height + 44f
    if (thoughtLayout != null) {
        totalH += thoughtLayout.height + 72f
    }
    if (tagsLine.isNotEmpty()) {
        totalH += 52f
    }
    totalH += 120f + padV
    val heightPx = totalH.toInt().coerceIn(720, 3200)

    val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    canvas.drawColor(theme.bgColor.toArgb())

    // Decorative outer card border
    val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = theme.cardBorder.toArgb()
        style = Paint.Style.STROKE
        strokeWidth = 3f
    }
    canvas.drawRoundRect(RectF(36f, 36f, widthPx - 36f, heightPx - 36f), 32f, 32f, borderPaint)

    var cursorY = padV + 68f
    canvas.drawText("“", padH - 8f, cursorY, markPaint)
    cursorY += 24f

    // Left color accent bar beside quote
    val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = accentColor.toArgb()
        style = Paint.Style.FILL
    }
    canvas.drawRoundRect(
        RectF(padH, cursorY + 4f, padH + 8f, cursorY + quoteLayout.height - 4f),
        4f,
        4f,
        barPaint,
    )
    canvas.save()
    canvas.translate(padH + 28f, cursorY)
    quoteLayout.draw(canvas)
    canvas.restore()
    cursorY += quoteLayout.height + 44f

    if (thoughtLayout != null) {
        val boxBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = theme.thoughtBg.toArgb()
            style = Paint.Style.FILL
        }
        val boxH = thoughtLayout.height + 44f
        canvas.drawRoundRect(RectF(padH, cursorY, widthPx - padH, cursorY + boxH), 20f, 20f, boxBgPaint)
        canvas.save()
        canvas.translate(padH + 24f, cursorY + 22f)
        thoughtLayout.draw(canvas)
        canvas.restore()
        cursorY += boxH + 28f
    }

    if (tagsLine.isNotEmpty()) {
        val tagPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = accentColor.toArgb()
            textSize = 28f
            typeface = Typeface.SANS_SERIF
        }
        canvas.drawText(tagsLine, padH, cursorY + 26f, tagPaint)
        cursorY += 52f
    }

    val dividerY = heightPx - padV - 74f
    canvas.drawLine(padH, dividerY, widthPx - padH, dividerY, borderPaint)

    val bookLine = buildString {
        append("《").append(bookTitle.ifBlank { "未命名书籍" }).append("》")
        if (bookAuthor.isNotBlank()) append(" · ").append(bookAuthor.trim())
    }
    canvas.drawText(bookLine, padH, dividerY + 48f, metaPaint)
    if (note.chapterTitle.isNotBlank()) {
        canvas.drawText(note.chapterTitle.trim(), padH, dividerY + 86f, metaPaint)
    }
    val brandText = "境阅 · OmniReader"
    val brandW = metaPaint.measureText(brandText)
    canvas.drawText(brandText, widthPx - padH - brandW, dividerY + 48f, metaPaint)

    val fileName = "OmniReader_Quote_${System.currentTimeMillis()}.png"
    return try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/OmniReader")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            if (uri != null) {
                resolver.openOutputStream(uri)?.use { out ->
                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                }
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                "已保存金句卡片到相册"
            } else {
                "保存失败：无法创建相册条目"
            }
        } else {
            val dir = File(context.getExternalFilesDir(Environment.DIRECTORY_PICTURES), "OmniReader")
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, fileName)
            FileOutputStream(outFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            }
            "已保存金句卡片至 ${outFile.name}"
        }
    } catch (e: Exception) {
        "保存失败：${e.message ?: "未知错误"}"
    } finally {
        bitmap.recycle()
    }
}

@Composable
internal fun NoteQuoteCardSheet(
    note: HighlightNoteRecord,
    bookTitle: String,
    bookAuthor: String,
    onCopyShareText: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val pal = LocalWeReadPalette.current
    var selectedThemeIdx by remember { mutableStateOf(0) }
    var saveStatus by remember { mutableStateOf<String?>(null) }
    val theme = QUOTE_CARD_THEMES[selectedThemeIdx]
    val accentColor = when (AnnotationColor.fromWireValue(note.color)) {
        AnnotationColor.YELLOW -> Color(0xFFE5A932)
        AnnotationColor.BLUE -> Color(0xFF4F93E8)
        AnnotationColor.GREEN -> Color(0xFF4CAF7D)
        AnnotationColor.PINK -> Color(0xFFE66D8E)
        AnnotationColor.PURPLE -> Color(0xFF9C7CF4)
    }
    val tags = remember(note.tags) { normalizeHighlightTags(note.tags) }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x59000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Surface(
            color = pal.surface,
            shape = RoundedCornerShape(topStart = 22.dp, topEnd = 22.dp),
            shadowElevation = 14.dp,
            modifier = Modifier
                .fillMaxWidth()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 18.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Box(
                        modifier = Modifier
                            .width(36.dp)
                            .height(4.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(pal.hairline),
                    )
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "金句卡片",
                        color = pal.primaryText,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f),
                    )
                    Text(
                        text = "关闭",
                        color = pal.secondaryText,
                        fontSize = 13.sp,
                        modifier = Modifier
                            .clickable(onClick = onDismiss)
                            .padding(horizontal = 6.dp, vertical = 4.dp),
                    )
                }

                // 卡片预览区
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(theme.bgColor)
                        .border(1.dp, theme.cardBorder, RoundedCornerShape(16.dp))
                        .padding(horizontal = 20.dp, vertical = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text(
                        text = "“",
                        color = accentColor,
                        fontSize = 36.sp,
                        fontFamily = FontFamily.Serif,
                        lineHeight = 32.sp,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box(
                            modifier = Modifier
                                .width(3.dp)
                                .height(48.dp)
                                .clip(RoundedCornerShape(2.dp))
                                .background(accentColor),
                        )
                        Text(
                            text = note.quoteText.trim(),
                            color = theme.primaryText,
                            fontSize = 15.sp,
                            lineHeight = 24.sp,
                            fontFamily = FontFamily.Serif,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    if (note.noteText.isNotBlank()) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(10.dp))
                                .background(theme.thoughtBg)
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                        ) {
                            Text(
                                text = "想法：${note.noteText.trim()}",
                                color = theme.primaryText,
                                fontSize = 13.sp,
                                lineHeight = 20.sp,
                            )
                        }
                    }
                    if (tags.isNotEmpty()) {
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            tags.forEach { tag ->
                                Text(
                                    text = "#$tag",
                                    color = accentColor,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }
                        }
                    }
                    Spacer(modifier = Modifier.height(2.dp))
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(0.8.dp)
                            .background(theme.cardBorder),
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = if (bookAuthor.isNotBlank()) "《$bookTitle》 · $bookAuthor" else "《$bookTitle》",
                                color = theme.secondaryText,
                                fontSize = 12.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (note.chapterTitle.isNotBlank()) {
                                Text(
                                    text = note.chapterTitle,
                                    color = theme.secondaryText.copy(alpha = 0.85f),
                                    fontSize = 11.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                        Text(
                            text = "境阅",
                            color = theme.secondaryText.copy(alpha = 0.8f),
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }

                // 模板切换条
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("风格", color = pal.secondaryText, fontSize = 12.sp)
                    QUOTE_CARD_THEMES.forEachIndexed { idx, opt ->
                        val active = idx == selectedThemeIdx
                        Text(
                            text = opt.label,
                            color = if (active) pal.accent else pal.secondaryText,
                            fontSize = 12.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                            modifier = Modifier
                                .clip(RoundedCornerShape(10.dp))
                                .background(if (active) weReadAccentSoftBg(pal) else pal.controlBg)
                                .clickable { selectedThemeIdx = idx }
                                .padding(horizontal = 10.dp, vertical = 5.dp),
                        )
                    }
                }

                if (saveStatus != null) {
                    Text(
                        text = saveStatus!!,
                        color = pal.accent,
                        fontSize = 12.sp,
                    )
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    OutlinedButton(
                        onClick = {
                            val shareText = formatQuoteShareText(note, bookTitle, bookAuthor)
                            onCopyShareText(shareText)
                            saveStatus = "已复制金句文案"
                        },
                        modifier = Modifier.weight(1f),
                    ) {
                        Text("复制文案")
                    }
                    Button(
                        onClick = {
                            saveStatus = saveQuoteCardPng(context, note, bookTitle, bookAuthor, theme, accentColor)
                        },
                        colors = ButtonDefaults.buttonColors(containerColor = pal.accent, contentColor = Color.White),
                        modifier = Modifier.weight(1f),
                    ) {
                        Text("保存卡片图片")
                    }
                }
            }
        }
    }
}
