package com.airship

import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.platform.IncomingPackageAlerting
import com.airship.corebridge.platform.TransferConfirmationAlerting
import com.airship.features.receive.ReceiveScreenStatus
import com.airship.features.receive.ReceiveViewModel
import com.airship.features.send.SendTransferStatus
import com.airship.features.send.SendViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

private class RecordingTransferVibrator : IncomingPackageAlerting, TransferConfirmationAlerting {
    var incomingAlertCount: Int = 0
        private set
    var confirmationAlertCount: Int = 0
        private set

    override fun notifyIncomingPackage() {
        incomingAlertCount += 1
    }

    override fun notifyTransferConfirmed() {
        confirmationAlertCount += 1
    }
}

private class FailingSendBridge(
    private val delegate: MockCoreBridge = MockCoreBridge(),
    private val failureMessage: String = "Transfer rejected by peer"
) : AirShipCoreBridge by delegate {
    override suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): BridgeResult<Unit> = BridgeResult.Failure(failureMessage)
}

@OptIn(ExperimentalCoroutinesApi::class)
class TransferVibrationTest {

    private lateinit var mockBridge: MockCoreBridge
    private lateinit var vibrator: RecordingTransferVibrator

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        mockBridge = MockCoreBridge()
        vibrator = RecordingTransferVibrator()
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun testIncomingOfferVibratesForDownloadPromptAndCompletionVibratesForConfirmation() = runTest {
        val receiveViewModel = ReceiveViewModel(
            coreBridge = mockBridge,
            incomingPackageAlert = vibrator,
            transferConfirmationAlert = vibrator
        )
        receiveViewModel.startObserving()

        val offer = IncomingPackageBridgeModel(
            packageId = "pkg_vibrate_1",
            senderAlias = "Alice Phone",
            items = listOf(
                IncomingItemBridgeModel("item_1", "photo.jpg", 2048L, "image/jpeg"),
                IncomingItemBridgeModel("item_2", "note.txt", 64L, "text/plain", isTextSnippet = true, textContent = "Hi")
            )
        )
        mockBridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(offer))

        assertTrue(receiveViewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived)
        assertEquals(1, vibrator.incomingAlertCount)
        assertEquals(0, vibrator.confirmationAlertCount)

        // Downloading a single remaining item should not re-trigger the incoming alert or confirmation yet.
        receiveViewModel.downloadSingleItem("item_1")
        assertTrue(receiveViewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived)
        assertEquals(1, vibrator.incomingAlertCount)
        assertEquals(0, vibrator.confirmationAlertCount)

        // Downloading the remaining item completes the package and triggers the confirmation vibration.
        receiveViewModel.downloadAllItems()
        assertEquals(ReceiveScreenStatus.Completed, receiveViewModel.uiState.value.screenStatus)
        assertEquals(1, vibrator.incomingAlertCount)
        assertEquals(1, vibrator.confirmationAlertCount)
    }

    @Test
    fun testDecliningIncomingPackageDoesNotVibrateForConfirmation() = runTest {
        val receiveViewModel = ReceiveViewModel(
            coreBridge = mockBridge,
            incomingPackageAlert = vibrator,
            transferConfirmationAlert = vibrator
        )
        receiveViewModel.startObserving()

        val offer = IncomingPackageBridgeModel(
            packageId = "pkg_vibrate_decline",
            senderAlias = "Bob Phone",
            items = listOf(IncomingItemBridgeModel("item_1", "doc.pdf", 4096L, "application/pdf"))
        )
        mockBridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(offer))
        assertEquals(1, vibrator.incomingAlertCount)

        receiveViewModel.declineIncomingPackage()
        assertEquals(ReceiveScreenStatus.Waiting, receiveViewModel.uiState.value.screenStatus)
        assertEquals(0, vibrator.confirmationAlertCount)
    }

    @Test
    fun testSuccessfulSendVibratesWhenConfirmationAppears() = runTest {
        val sendViewModel = SendViewModel(
            coreBridge = mockBridge,
            transferConfirmationAlert = vibrator
        )
        sendViewModel.addTextSnippet("Hello AirShip")
        sendViewModel.dispatchPackage("USER_BOB")

        assertEquals(SendTransferStatus.Completed, sendViewModel.uiState.value.transferStatus)
        assertEquals(0, vibrator.incomingAlertCount)
        assertEquals(1, vibrator.confirmationAlertCount)
    }

    @Test
    fun testFailedSendDoesNotVibrateForConfirmation() = runTest {
        val failingBridge = FailingSendBridge(mockBridge)
        val sendViewModel = SendViewModel(
            coreBridge = failingBridge,
            transferConfirmationAlert = vibrator
        )
        sendViewModel.addTextSnippet("Hello AirShip")
        sendViewModel.dispatchPackage("USER_BOB")

        assertTrue(sendViewModel.uiState.value.transferStatus is SendTransferStatus.Error)
        assertEquals(0, vibrator.confirmationAlertCount)
    }
}
