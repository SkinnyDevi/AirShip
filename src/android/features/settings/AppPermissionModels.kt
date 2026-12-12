package com.airship.features.settings

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.annotation.StringRes
import androidx.core.content.ContextCompat
import com.airship.corebridge.NetworkInterfaceState
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R

// -----------------------------------------------------------------------------
// 1. Permission Enums & Models
// -----------------------------------------------------------------------------

enum class AppPermissionKind(
    @param:StringRes val titleRes: Int,
    val opensDedicatedDetailView: Boolean = false,
    val showsStatusBadge: Boolean = true
) {
    Camera(titleRes = R.string.airship_camera),
    Files(titleRes = R.string.airship_photos_files),
    LocalNetworkDiscovery(titleRes = R.string.airship_local_network_discovery, opensDedicatedDetailView = true),
    Language(titleRes = R.string.airship_language, showsStatusBadge = false)
}

enum class AppPermissionStatus(@param:StringRes val badgeLabelRes: Int) {
    Authorized(badgeLabelRes = R.string.airship_allowed),
    NotDetermined(badgeLabelRes = R.string.airship_not_set),
    Denied(badgeLabelRes = R.string.airship_denied),
    Unavailable(badgeLabelRes = R.string.airship_unavailable)
}

enum class AppPermissionAction(@param:StringRes val buttonLabelRes: Int? = null) {
    RequestAccess(buttonLabelRes = R.string.airship_allow),
    OpenSystemSettings(buttonLabelRes = R.string.tab_settings),
    OpenDetailView,
    None
}

data class AppPermissionItem(
    val kind: AppPermissionKind,
    val status: AppPermissionStatus,
    val action: AppPermissionAction,
    val detailSummary: UiText,
    val runtimePermissions: List<String> = emptyList()
)

// -----------------------------------------------------------------------------
// 2. Pure Status Resolution Helpers
// -----------------------------------------------------------------------------

fun resolvePermissionAction(
    kind: AppPermissionKind,
    status: AppPermissionStatus
): AppPermissionAction {
    if (kind.opensDedicatedDetailView) return AppPermissionAction.OpenDetailView
    if (kind == AppPermissionKind.Language) return AppPermissionAction.OpenSystemSettings
    return when (status) {
        AppPermissionStatus.Authorized, AppPermissionStatus.Unavailable -> AppPermissionAction.None
        AppPermissionStatus.NotDetermined -> AppPermissionAction.RequestAccess
        AppPermissionStatus.Denied -> AppPermissionAction.OpenSystemSettings
    }
}

fun buildLocalNetworkPermissionItem(networkState: NetworkInterfaceState): AppPermissionItem {
    val status = when (networkState) {
        is NetworkInterfaceState.Active -> AppPermissionStatus.Authorized
        is NetworkInterfaceState.Failed -> AppPermissionStatus.Denied
        else -> AppPermissionStatus.NotDetermined
    }
    return AppPermissionItem(
        kind = AppPermissionKind.LocalNetworkDiscovery,
        status = status,
        action = AppPermissionAction.OpenDetailView,
        detailSummary = networkState.statusText
    )
}

// -----------------------------------------------------------------------------
// 3. Permission Inspector Interface & Implementations (DIP / LSP)
// -----------------------------------------------------------------------------

interface PermissionInspector {
    fun inspectPermissions(networkState: NetworkInterfaceState): List<AppPermissionItem>
}

class AndroidPermissionInspector(
    private val context: Context
) : PermissionInspector {

    override fun inspectPermissions(networkState: NetworkInterfaceState): List<AppPermissionItem> =
        listOf(
            inspectCameraPermission(),
            inspectMediaPermission(),
            buildLocalNetworkPermissionItem(networkState),
            inspectLanguagePermission()
        )

    private fun isGranted(permission: String): Boolean =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    private fun inspectCameraPermission(): AppPermissionItem {
        val status = if (isGranted(Manifest.permission.CAMERA)) AppPermissionStatus.Authorized else AppPermissionStatus.NotDetermined
        return AppPermissionItem(
            kind = AppPermissionKind.Camera,
            status = status,
            action = resolvePermissionAction(AppPermissionKind.Camera, status),
            detailSummary = UiText.Resource(R.string.airship_capture_photos_directly_into_your_airship_packag),
            runtimePermissions = listOf(Manifest.permission.CAMERA)
        )
    }

    private fun inspectMediaPermission(): AppPermissionItem {
        val permissions = requiredMediaPermissions()
        val status = if (permissions.all { isGranted(it) }) AppPermissionStatus.Authorized else AppPermissionStatus.NotDetermined
        return AppPermissionItem(
            kind = AppPermissionKind.Files,
            status = status,
            action = resolvePermissionAction(AppPermissionKind.Files, status),
            detailSummary = UiText.Resource(R.string.airship_access_photos_videos_and_files_to_share_with_nea),
            runtimePermissions = permissions
        )
    }

    private fun inspectLanguagePermission(): AppPermissionItem = AppPermissionItem(
        kind = AppPermissionKind.Language,
        status = AppPermissionStatus.Authorized,
        action = resolvePermissionAction(AppPermissionKind.Language, AppPermissionStatus.Authorized),
        detailSummary = UiText.Resource(R.string.airship_choose_airship_s_display_language_in_system_sett)
    )

    private fun requiredMediaPermissions(): List<String> = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> listOf(
            Manifest.permission.READ_MEDIA_IMAGES,
            Manifest.permission.READ_MEDIA_VIDEO
        )
        else -> listOf(Manifest.permission.READ_EXTERNAL_STORAGE)
    }
}

class MockPermissionInspector(
    private var staticItems: List<AppPermissionItem> = emptyList()
) : PermissionInspector {
    override fun inspectPermissions(networkState: NetworkInterfaceState): List<AppPermissionItem> {
        if (staticItems.isNotEmpty()) return staticItems
        return listOf(
            AppPermissionItem(
                kind = AppPermissionKind.Camera,
                status = AppPermissionStatus.Authorized,
                action = AppPermissionAction.None,
                detailSummary = UiText.Resource(R.string.airship_camera_ready)
            ),
            buildLocalNetworkPermissionItem(networkState)
        )
    }
}
