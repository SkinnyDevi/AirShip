package com.airship.features.trustlist

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AccountCircle
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.PeerBridgeModel
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.airShipGlassSurface

private object TrustListMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 16.dp
    val SearchBarSpacing = 10.dp
    val AddButtonSize = 44.dp
    val AddButtonIconSize = 18.dp
    val DrawerSpacing = 12.dp
    val DrawerPadding = 16.dp
    val DrawerButtonVerticalPadding = 10.dp
    val PeerRowSpacing = 14.dp
    val PeerRowVerticalPadding = 10.dp
    val PeerAvatarSize = 32.dp
    val TrustIconSize = 22.dp
    val DeleteIconSize = 18.dp
}

@Composable
private fun SearchAndAddBar(
    searchQuery: String,
    isExpanded: Boolean,
    onSearchQueryChanged: (String) -> Unit,
    onToggleDrawer: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(TrustListMetrics.SearchBarSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        TextField(
            value = searchQuery,
            onValueChange = onSearchQueryChanged,
            singleLine = true,
            placeholder = { Text("Search by USER_NAME_ID", color = AirShipColors.TextSecondary) },
            leadingIcon = {
                Icon(Icons.Rounded.Search, contentDescription = "Search", tint = AirShipColors.TextSecondary)
            },
            modifier = Modifier.weight(1f).airShipGlassSurface(shape = CircleShape, shadowElevation = 8.dp),
            colors = TextFieldDefaults.colors(
                focusedContainerColor = Color.Transparent,
                unfocusedContainerColor = Color.Transparent,
                focusedIndicatorColor = Color.Transparent,
                unfocusedIndicatorColor = Color.Transparent,
                focusedTextColor = AirShipColors.TextPrimary,
                unfocusedTextColor = AirShipColors.TextPrimary
            )
        )
        IconButton(
            onClick = onToggleDrawer,
            modifier = Modifier
                .size(TrustListMetrics.AddButtonSize)
                .clip(CircleShape)
                .background(AirShipColors.AccentCyan)
        ) {
            Icon(
                imageVector = if (isExpanded) Icons.Rounded.Close else Icons.Rounded.Add,
                contentDescription = "Add User",
                tint = AirShipColors.PrimaryDarkBackground,
                modifier = Modifier.size(TrustListMetrics.AddButtonIconSize)
            )
        }
    }
}

@Composable
private fun AddUserDrawer(
    userIdInput: String,
    userAliasInput: String,
    onUserIdChanged: (String) -> Unit,
    onUserAliasChanged: (String) -> Unit,
    onSubmit: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
            .padding(TrustListMetrics.DrawerPadding),
        verticalArrangement = Arrangement.spacedBy(TrustListMetrics.DrawerSpacing)
    ) {
        OutlinedTextField(
            value = userIdInput,
            onValueChange = onUserIdChanged,
            label = { Text("Remote USER_NAME_ID") },
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = userAliasInput,
            onValueChange = onUserAliasChanged,
            label = { Text("Display Alias (optional)") },
            modifier = Modifier.fillMaxWidth()
        )
        Button(
            onClick = onSubmit,
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(vertical = TrustListMetrics.DrawerButtonVerticalPadding),
            colors = ButtonDefaults.buttonColors(
                containerColor = AirShipColors.AccentCyan,
                contentColor = AirShipColors.PrimaryDarkBackground
            ),
            shape = CircleShape
        ) {
            Text(text = "Add User", fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun PeerListRow(
    peer: PeerBridgeModel,
    onToggleTrust: (PeerBridgeModel) -> Unit,
    onRemovePeer: (PeerBridgeModel) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = TrustListMetrics.PeerRowVerticalPadding),
        horizontalArrangement = Arrangement.spacedBy(TrustListMetrics.PeerRowSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = Icons.Rounded.AccountCircle,
            contentDescription = "Avatar",
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(TrustListMetrics.PeerAvatarSize)
        )
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(text = peer.displayAlias, color = AirShipColors.TextPrimary, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            Text(text = peer.identifier, color = AirShipColors.TextSecondary, fontSize = 12.sp)
        }
        IconButton(onClick = { onToggleTrust(peer) }) {
            Icon(
                imageVector = if (peer.isTrusted) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                contentDescription = "Trust Toggle",
                tint = if (peer.isTrusted) AirShipColors.AccentHeart else AirShipColors.TextSecondary,
                modifier = Modifier.size(TrustListMetrics.TrustIconSize)
            )
        }
        IconButton(onClick = { onRemovePeer(peer) }) {
            Icon(
                imageVector = Icons.Rounded.Delete,
                contentDescription = "Delete",
                tint = AirShipColors.DestructiveRed,
                modifier = Modifier.size(TrustListMetrics.DeleteIconSize)
            )
        }
    }
}

@Composable
private fun PeerList(
    peers: List<PeerBridgeModel>,
    onToggleTrust: (PeerBridgeModel) -> Unit,
    onRemovePeer: (PeerBridgeModel) -> Unit,
    modifier: Modifier = Modifier
) {
    LazyColumn(
        modifier = modifier
            .fillMaxWidth()
            .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
            .padding(horizontal = TrustListMetrics.DrawerPadding, vertical = 8.dp)
    ) {
        items(peers, key = { it.identifier }) { peer ->
            PeerListRow(peer = peer, onToggleTrust = onToggleTrust, onRemovePeer = onRemovePeer)
        }
    }
}

@Composable
fun TrustListScreen(
    viewModel: TrustListViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryDarkBackground)) {
        Column(
            modifier = Modifier.fillMaxSize().padding(TrustListMetrics.ScreenPadding),
            verticalArrangement = Arrangement.spacedBy(TrustListMetrics.SectionSpacing),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            SearchAndAddBar(
                searchQuery = uiState.searchQuery,
                isExpanded = uiState.isAddDrawerExpanded,
                onSearchQueryChanged = { viewModel.updateSearchQuery(it) },
                onToggleDrawer = { viewModel.toggleAddDrawer() }
            )
            if (uiState.isAddDrawerExpanded) {
                AddUserDrawer(
                    userIdInput = uiState.newUserIdInput,
                    userAliasInput = uiState.newUserAliasInput,
                    onUserIdChanged = { viewModel.updateNewUserId(it) },
                    onUserAliasChanged = { viewModel.updateNewUserAlias(it) },
                    onSubmit = { viewModel.submitNewUser() }
                )
            }
            PeerList(
                peers = uiState.filteredPeers,
                onToggleTrust = { viewModel.toggleTrust(it) },
                onRemovePeer = { viewModel.removePeer(it) },
                modifier = Modifier.weight(1f)
            )
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
    }
}
