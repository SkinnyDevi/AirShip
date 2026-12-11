package com.airship.features.settings

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import com.airship.corebridge.NetworkInterfaceState

// -----------------------------------------------------------------------------
// 1. Permission Enums & Models
// -----------------------------------------------------------------------------

enum class AppPermissionKind(
    val title: String,
    val opensDedicatedDetailView: Boolean = false
) {
    Camera(title = "Camera"),
    Files(title = "Photos & Files"),
    LocalNetworkDiscovery(title = "Local Network Discovery", opensDedicatedDetailView = true)
}

enum class AppPermissionStatus(val badgeLabel: String) {
    Authorized(badgeLabel = "Allowed"),
    NotDetermined(badgeLabel = "Not Set"),
    Denied(badgeLabel = "Denied"),
    Unavailable(badgeLabel = "Unavailable")
}

enum class AppPermissionAction(val buttonLabel: String) {
    RequestAccess(buttonLabel = "Allow"),
    OpenSystemSettings(buttonLabel = "Settings"),
    OpenDetailView(buttonLabel = ""),
    None(buttonLabel = "")
}

data class AppPermissionItem(
    val kind: AppPermissionKind,
    val status: AppPermissionStatus,
    val action: AppPermissionAction,
    val detailSummary: String,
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
        detailSummary = networkState.statusDescription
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
            buildLocalNetworkPermissionItem(networkState)
        )

    private fun isGranted(permission: String): Boolean =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    private fun inspectCameraPermission(): AppPermissionItem {
        val status = if (isGranted(Manifest.permission.CAMERA)) AppPermissionStatus.Authorized else AppPermissionStatus.NotDetermined
        return AppPermissionItem(
            kind = AppPermissionKind.Camera,
            status = status,
            action = resolvePermissionAction(AppPermissionKind.Camera, status),
            detailSummary = "Capture photos directly into your AirShip package.",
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
            detailSummary = "Access photos, videos, and files to share with nearby peers.",
            runtimePermissions = permissions
        )
    }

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
                detailSummary = "Camera ready"
            ),
            buildLocalNetworkPermissionItem(networkState)
        )
    }
}
