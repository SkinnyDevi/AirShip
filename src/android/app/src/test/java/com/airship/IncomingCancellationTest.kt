package com.airship

import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.TransferCancellationConstants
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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class IncomingCancellationTest {

    private lateinit var mockBridge: MockCoreBridge

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        mockBridge = MockCoreBridge()
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun testSenderCancellationWhileOfferPendingResetsToWaiting() = runTest {
        val receiveViewModel = ReceiveViewModel(mockBridge)
        receiveViewModel.startObserving()

        val offer = IncomingPackageBridgeModel(
            packageId = "pkg_101",
            senderAlias = "iPhone 16",
            items = listOf(IncomingItemBridgeModel("i1", "note.txt", 128L, "text/plain", isTextSnippet = true))
        )
        mockBridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(offer))
        assertTrue(receiveViewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived)

        mockBridge.emitIncomingEvent(
            IncomingPackageEvent.CancelledBySender("pkg_101", TransferCancellationConstants.WireCancelledBySenderMessage)
        )
        assertEquals(ReceiveScreenStatus.Waiting, receiveViewModel.uiState.value.screenStatus)
        assertNull(receiveViewModel.uiState.value.activePackageId)
        assertNull(receiveViewModel.uiState.value.senderAlias)
        assertEquals(
            TransferCancellationConstants.ReceiverCancelledBySenderAlert,
            receiveViewModel.uiState.value.cancellationAlertMessage
        )

        receiveViewModel.dismissCancellationAlert()
        assertNull(receiveViewModel.uiState.value.cancellationAlertMessage)
    }

    @Test
    fun testSenderCancellationForDifferentPackageIdIsIgnored() = runTest {
        val receiveViewModel = ReceiveViewModel(mockBridge)
        receiveViewModel.startObserving()

        val offer = IncomingPackageBridgeModel(
            packageId = "pkg_active",
            senderAlias = "Pixel 9",
            items = listOf(IncomingItemBridgeModel("i1", "image.jpg", 4096L, "image/jpeg"))
        )
        mockBridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(offer))

        mockBridge.emitIncomingEvent(
            IncomingPackageEvent.CancelledBySender("pkg_other", TransferCancellationConstants.WireCancelledBySenderMessage)
        )
        assertTrue(receiveViewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived)
        assertEquals("pkg_active", receiveViewModel.uiState.value.activePackageId)
        assertNull(receiveViewModel.uiState.value.cancellationAlertMessage)
    }

    @Test
    fun testSenderCancellationIgnoredAfterPackageAlreadyCompleted() = runTest {
        val receiveViewModel = ReceiveViewModel(mockBridge)
        receiveViewModel.startObserving()

        val offer = IncomingPackageBridgeModel(
            packageId = "pkg_done",
            senderAlias = "MacBook",
            items = listOf(IncomingItemBridgeModel("i1", "doc.pdf", 8192L, "application/pdf"))
        )
        mockBridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(offer))
        receiveViewModel.downloadAllItems()
        assertEquals(ReceiveScreenStatus.Completed, receiveViewModel.uiState.value.screenStatus)

        mockBridge.emitIncomingEvent(
            IncomingPackageEvent.CancelledBySender("pkg_done", TransferCancellationConstants.WireCancelledBySenderMessage)
        )
        assertEquals(ReceiveScreenStatus.Completed, receiveViewModel.uiState.value.screenStatus)
        assertNull(receiveViewModel.uiState.value.cancellationAlertMessage)
    }

    @Test
    fun testSendViewModelCancelActiveTransferResetsToStagedAndNotifiesBridge() = runTest {
        val sendViewModel = SendViewModel(mockBridge)
        sendViewModel.addTextSnippet("Hello AirShip")
        sendViewModel.cancelActiveTransfer()

        assertEquals(1, mockBridge.cancelOutgoingTransferCallCount)
        assertEquals(SendTransferStatus.Staged, sendViewModel.uiState.value.transferStatus)
    }
}
