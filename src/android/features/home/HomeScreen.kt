package com.airship.features.home

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.BlimpLogo
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.SegmentedToggle
import com.skdvcsm.airship.R

private object HomeScreenMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 28.dp
    val LogoSize = 140.dp
    val IdentitySpacing = 8.dp
    val ToggleHorizontalPadding = 48.dp
    val SubtitleFontSize = 15.sp
    val IdentityFontSize = 24.sp
}

@Composable
private fun IdentityHeader(userNameId: String) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(HomeScreenMetrics.IdentitySpacing)
    ) {
        Text(
            text = stringResource(R.string.your_identity),
            color = AirShipColors.TextSecondary,
            fontSize = HomeScreenMetrics.SubtitleFontSize
        )
        Text(
            text = userNameId,
            color = AirShipColors.TextPrimary,
            fontSize = HomeScreenMetrics.IdentityFontSize,
            fontWeight = FontWeight.Bold,
            fontFamily = FontFamily.Monospace
        )
    }
}

@Composable
fun HomeScreen(
    viewModel: HomeViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(AirShipColors.PrimaryDarkBackground)
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(HomeScreenMetrics.ScreenPadding),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(HomeScreenMetrics.SectionSpacing)
        ) {
            Spacer(modifier = Modifier.weight(1f))
            BlimpLogo(size = HomeScreenMetrics.LogoSize)
            IdentityHeader(userNameId = uiState.userNameId)
            SegmentedToggle(
                selectedOption = uiState.selectedMode,
                onOptionSelected = { viewModel.updateSelectedMode(it) },
                modifier = Modifier.padding(horizontal = HomeScreenMetrics.ToggleHorizontalPadding)
            )
            Spacer(modifier = Modifier.weight(1f))
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
    }
}
