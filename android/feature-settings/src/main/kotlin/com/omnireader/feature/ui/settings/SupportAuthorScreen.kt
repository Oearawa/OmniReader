package com.omnireader.feature.ui.settings

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.omnireader.feature.ui.theme.LocalWeReadPalette
import com.omnireader.feature.ui.theme.OMNI_READABLE_MAX_WIDTH_DP
import com.omnireader.feature.ui.theme.OmniGroupedCard
import com.omnireader.feature.ui.theme.OmniShapeTokens
import com.omnireader.feature.ui.theme.OmniSpacingTokens
import com.omnireader.feature.ui.theme.WeReadIconName
import com.omnireader.feature.ui.theme.WeReadLineIcon
import com.omnireader.feature.ui.theme.WeReadPrimaryPillButton
import com.omnireader.feature.ui.theme.WeReadTonalPillButton
import com.omnireader.feature.ui.theme.omniSurfacePalette
import com.omnireader.feature.ui.theme.weReadAccentSoftBg

const val SUPPORT_AUTHOR_AFDIAN_URL =
    "https://afdian.com/a/oearawa?utm_source=copylink&utm_medium=link"

const val SUPPORT_AUTHOR_THANK_YOU_TITLE = "感谢你的支持！"
const val SUPPORT_AUTHOR_THANK_YOU_BODY = "如果你喜欢这款应用，可以在爱发电支持我！"
const val SUPPORT_AUTHOR_DISCLAIMER_TEXT =
    "赞助完全基于个人自愿，属于对作者持续开发与维护的无偿鼓励，不构成任何商品交易或付费服务承诺。" +
        "应用内全部功能均免费提供，不会因是否赞助而产生差异；赞助前请根据自身情况量力而行。"

@Composable
fun SupportAuthorContent(
    onOpenInBrowser: () -> Unit,
    onCopyLink: () -> Unit,
    modifier: Modifier = Modifier,
    embeddedInScroll: Boolean = false,
) {
    val pal = LocalWeReadPalette.current
    val surfacePal = omniSurfacePalette(pal.isDark)

    val bodyContent: @Composable () -> Unit = {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_CARD),
        ) {
            // Thank-you hero card
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_SPACIOUS),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_RELAXED),
                ) {
                    Surface(
                        color = weReadAccentSoftBg(pal),
                        shape = CircleShape,
                        modifier = Modifier.size(44.dp),
                    ) {
                        Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxSize()) {
                            WeReadLineIcon(
                                name = WeReadIconName.HEART,
                                tint = surfacePal.accent,
                                size = 22.dp,
                            )
                        }
                    }
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text(
                            text = SUPPORT_AUTHOR_THANK_YOU_TITLE,
                            color = surfacePal.inkPrimary,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                        )
                        Text(
                            text = SUPPORT_AUTHOR_THANK_YOU_BODY,
                            color = surfacePal.inkSecondary,
                            fontSize = 14.sp,
                            lineHeight = 20.sp,
                        )
                    }
                }
            }

            // Afdian link & action buttons card
            SettingsGroupHeader("爱发电主页")
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
            ) {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_DEFAULT),
                ) {
                    Surface(
                        color = surfacePal.paperElevated,
                        shape = RoundedCornerShape(OmniShapeTokens.RADIUS_CONTROL),
                        border = BorderStroke(OmniShapeTokens.HAIRLINE_WIDTH, surfacePal.inkHairline),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        SelectionContainer {
                            Text(
                                text = SUPPORT_AUTHOR_AFDIAN_URL,
                                color = surfacePal.inkPrimary,
                                fontSize = 13.sp,
                                lineHeight = 19.sp,
                                modifier = Modifier.padding(
                                    horizontal = OmniSpacingTokens.INSET_COMPACT,
                                    vertical = 10.dp,
                                ),
                            )
                        }
                    }

                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(OmniSpacingTokens.STACK_TIGHT),
                    ) {
                        WeReadPrimaryPillButton(
                            text = "在浏览器中打开",
                            palette = pal,
                            onClick = onOpenInBrowser,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        WeReadTonalPillButton(
                            text = "复制链接",
                            palette = pal,
                            leadingIcon = WeReadIconName.COPY,
                            onClick = onCopyLink,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
            }

            // Voluntary disclaimer footer
            SettingsGroupHeader("免责声明")
            OmniGroupedCard(
                surfacePalette = surfacePal,
                contentPadding = PaddingValues(OmniSpacingTokens.INSET_DEFAULT),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(OmniSpacingTokens.INLINE_DEFAULT),
                    verticalAlignment = Alignment.Top,
                ) {
                    WeReadLineIcon(
                        name = WeReadIconName.INFO,
                        tint = surfacePal.inkSecondary,
                        size = 16.dp,
                        modifier = Modifier.padding(top = 2.dp),
                    )
                    Text(
                        text = SUPPORT_AUTHOR_DISCLAIMER_TEXT,
                        color = surfacePal.inkSecondary,
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }
    }

    if (embeddedInScroll) {
        Box(modifier = modifier.fillMaxWidth()) {
            bodyContent()
        }
    } else {
        Box(
            modifier = modifier
                .fillMaxSize()
                .background(surfacePal.paperCanvas),
            contentAlignment = Alignment.TopCenter,
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = OMNI_READABLE_MAX_WIDTH_DP.dp)
                    .fillMaxSize()
                    .displayCutoutPadding()
                    .verticalScroll(rememberScrollState())
                    .navigationBarsPadding()
                    .padding(
                        horizontal = OmniSpacingTokens.INSET_DEFAULT,
                        vertical = OmniSpacingTokens.INSET_DEFAULT,
                    ),
            ) {
                bodyContent()
                Spacer(modifier = Modifier.height(OmniSpacingTokens.SPACE_200))
            }
        }
    }
}
