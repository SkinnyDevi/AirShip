import AirShipDomain
import SwiftUI

public struct OrbitalPeerOffset: Equatable, Sendable {
	public let horizontal: CGFloat
	public let vertical: CGFloat

	public init(horizontal: CGFloat, vertical: CGFloat) {
		self.horizontal = horizontal
		self.vertical = vertical
	}
}

private enum PeerRadarMetrics {
	static let canvasSize: CGFloat = 310
	static let centerLogoSize: CGFloat = 104
	static let innerRingScale: CGFloat = 0.28
	static let middleRingScale: CGFloat = 0.38
	static let outerRingScale: CGFloat = 0.48
	static let primaryOrbitRadius: CGFloat = 116
	static let secondaryOrbitRadius: CGFloat = 138
	static let primaryRingCapacity: Int = 6
	static let peerNodeMaxWidth: CGFloat = 88
	static let peerNodeCornerRadius: CGFloat = 14
	static let peerAvatarSize: CGFloat = 32
	static let trustedBadgeSize: CGFloat = 11
	static let pulseCycleSeconds: TimeInterval = 2.8
	static let pulseMinRadiusScale: CGFloat = 0.17
	static let pulseMaxRadiusScale: CGFloat = 0.48
	static let pulseMaxOpacity: Double = 0.36
	static let pulseWaveOffsets: [Double] = [0.0, 0.5]
}

private enum PeerRadarCopy {
	static var loadingPeerLabel: String {
		AirShipLocalization.string("Loading...")
	}
}

public func radarPeerDisplayLabel(for peer: PeerBridgeModel) -> String {
	let trimmedAlias = peer.displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
	let trimmedPeerId = peer.id.trimmingCharacters(in: .whitespacesAndNewlines)
	let isUnresolvedAlias =
		trimmedAlias.isEmpty
		|| trimmedAlias.caseInsensitiveCompare(trimmedPeerId) == .orderedSame
	return isUnresolvedAlias ? PeerRadarCopy.loadingPeerLabel : trimmedAlias
}

public func radarPeerDeviceLabel(for peer: PeerBridgeModel) -> String? {
	let trimmedDeviceName = resolvedPeerDeviceName(peer.deviceName)
	guard !trimmedDeviceName.isEmpty else {
		return nil
	}

	let primaryLabel = radarPeerDisplayLabel(for: peer)
	guard trimmedDeviceName.caseInsensitiveCompare(primaryLabel) != .orderedSame else {
		return nil
	}

	return trimmedDeviceName
}

private func radialOffset(angleRadians: Double, radius: CGFloat) -> OrbitalPeerOffset {
	OrbitalPeerOffset(
		horizontal: CGFloat(cos(angleRadians)) * radius,
		vertical: CGFloat(sin(angleRadians)) * radius
	)
}

public func orbitalPeerOffset(
	atIndex peerIndex: Int,
	totalCount: Int,
	primaryRadius: CGFloat = 116,
	secondaryRadius: CGFloat = 138,
	primaryRingCapacity: Int = 6
) -> OrbitalPeerOffset {
	guard totalCount > 0, peerIndex >= 0, peerIndex < totalCount else {
		return OrbitalPeerOffset(horizontal: 0, vertical: 0)
	}
	let startAngle = -Double.pi / 2.0
	if totalCount <= primaryRingCapacity {
		let angleStep = (2.0 * Double.pi) / Double(totalCount)
		let angle = startAngle + (angleStep * Double(peerIndex))
		return radialOffset(angleRadians: angle, radius: primaryRadius)
	}
	if peerIndex < primaryRingCapacity {
		let angleStep = (2.0 * Double.pi) / Double(primaryRingCapacity)
		let angle = startAngle + (angleStep * Double(peerIndex))
		return radialOffset(angleRadians: angle, radius: primaryRadius)
	}
	let overflowCount = totalCount - primaryRingCapacity
	let overflowIndex = peerIndex - primaryRingCapacity
	let overflowStep = (2.0 * Double.pi) / Double(overflowCount)
	let staggerAngle = overflowStep * 0.5
	let angle = startAngle + staggerAngle + (overflowStep * Double(overflowIndex))
	return radialOffset(angleRadians: angle, radius: secondaryRadius)
}

public func sonarPulseProgress(
	elapsedSeconds: TimeInterval,
	cycleDuration: TimeInterval,
	waveOffset: Double
) -> Double {
	guard cycleDuration > 0 else { return 0 }
	let rawPhase = (elapsedSeconds / cycleDuration) + waveOffset
	let wrapped = rawPhase.truncatingRemainder(dividingBy: 1.0)
	return wrapped < 0 ? wrapped + 1.0 : wrapped
}

private func ringCirclePath(center: CGPoint, radius: CGFloat) -> Path {
	let diameter = radius * 2.0
	let origin = CGPoint(x: center.x - radius, y: center.y - radius)
	return Path(ellipseIn: CGRect(origin: origin, size: CGSize(width: diameter, height: diameter)))
}

private struct SonarRingsCanvas: View {
	var body: some View {
		Canvas { graphicsContext, canvasSize in
			let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
			let minSide = min(canvasSize.width, canvasSize.height)
			drawCenterGlow(in: &graphicsContext, center: center, minSide: minSide)
			drawRing(
				in: &graphicsContext, center: center, radius: minSide * PeerRadarMetrics.innerRingScale,
				alpha: 0.24, width: 1.0)
			drawRing(
				in: &graphicsContext, center: center, radius: minSide * PeerRadarMetrics.middleRingScale,
				alpha: 0.16, width: 1.25)
			drawRing(
				in: &graphicsContext, center: center, radius: minSide * PeerRadarMetrics.outerRingScale,
				alpha: 0.10, width: 1.5)
		}
	}

	private func drawCenterGlow(
		in graphicsContext: inout GraphicsContext, center: CGPoint, minSide: CGFloat
	) {
		let glowRadius = minSide * PeerRadarMetrics.innerRingScale
		let gradient = Gradient(colors: [
			AirShipTheme.accentCyan.opacity(0.18),
			AirShipTheme.accentCyan.opacity(0.0),
		])
		graphicsContext.fill(
			ringCirclePath(center: center, radius: glowRadius),
			with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: glowRadius)
		)
	}

	private func drawRing(
		in graphicsContext: inout GraphicsContext,
		center: CGPoint,
		radius: CGFloat,
		alpha: Double,
		width: CGFloat
	) {
		graphicsContext.stroke(
			ringCirclePath(center: center, radius: radius),
			with: .color(AirShipTheme.accentCyan.opacity(alpha)),
			lineWidth: width
		)
	}
}

private struct SonarPulseLayer: View {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		if !reduceMotion {
			TimelineView(.animation(paused: reduceMotion)) { timelineContext in
				pulseCanvas(at: timelineContext.date.timeIntervalSinceReferenceDate)
			}
		}
	}

	private func pulseCanvas(at elapsedSeconds: TimeInterval) -> some View {
		Canvas { graphicsContext, canvasSize in
			let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
			let minSide = min(canvasSize.width, canvasSize.height)
			for waveOffset in PeerRadarMetrics.pulseWaveOffsets {
				let progress = sonarPulseProgress(
					elapsedSeconds: elapsedSeconds,
					cycleDuration: PeerRadarMetrics.pulseCycleSeconds,
					waveOffset: waveOffset
				)
				drawPulseWave(in: &graphicsContext, center: center, minSide: minSide, progress: progress)
			}
		}
	}

	private func drawPulseWave(
		in graphicsContext: inout GraphicsContext,
		center: CGPoint,
		minSide: CGFloat,
		progress: Double
	) {
		let scaleSpan = PeerRadarMetrics.pulseMaxRadiusScale - PeerRadarMetrics.pulseMinRadiusScale
		let radiusScale = PeerRadarMetrics.pulseMinRadiusScale + (scaleSpan * CGFloat(progress))
		let radius = minSide * radiusScale
		let opacity = PeerRadarMetrics.pulseMaxOpacity * (1.0 - progress)
		graphicsContext.stroke(
			ringCirclePath(center: center, radius: radius),
			with: .color(AirShipTheme.accentCyan.opacity(opacity)),
			lineWidth: 1.5
		)
	}
}

private struct OrbitalPeerNodeView: View {
	let peer: PeerBridgeModel
	let offset: OrbitalPeerOffset
	let onSelectPeer: ((PeerBridgeModel) -> Void)?

	var body: some View {
		nodeContainer
			.offset(x: offset.horizontal, y: offset.vertical)
			.accessibilityElement(children: .combine)
			.accessibilityLabel(peerAccessibilityLabel)
			.transition(.scale.combined(with: .opacity))
	}

	@ViewBuilder
	private var nodeContainer: some View {
		if let onSelectPeer {
			Button {
				onSelectPeer(peer)
			} label: {
				peerNodeLabel
					.glassEffect(
						.regular.interactive(),
						in: .rect(cornerRadius: PeerRadarMetrics.peerNodeCornerRadius)
					)
			}
			.buttonStyle(.plain)
			.accessibilityHint(AirShipLocalization.string("Sends package to this user"))
		} else {
			peerNodeLabel
				.glassEffect(.regular, in: .rect(cornerRadius: PeerRadarMetrics.peerNodeCornerRadius))
		}
	}

	private var peerNodeLabel: some View {
		VStack(alignment: .center, spacing: 3) {
			peerAvatarBadge
			Text(radarPeerDisplayLabel(for: peer))
				.font(.caption2.weight(.medium))
				.foregroundStyle(AirShipTheme.textPrimary)
				.lineLimit(1)
				.multilineTextAlignment(.center)
			if let deviceLabel = radarPeerDeviceLabel(for: peer) {
				Text(deviceLabel)
					.font(.system(size: 10, weight: .regular))
					.foregroundStyle(AirShipTheme.textSecondary)
					.lineLimit(1)
					.multilineTextAlignment(.center)
			}
		}
		.frame(maxWidth: PeerRadarMetrics.peerNodeMaxWidth)
		.padding(.horizontal, 8)
		.padding(.vertical, 6)
		.overlay {
			if peer.isOwnAccountDevice {
				RoundedRectangle(cornerRadius: PeerRadarMetrics.peerNodeCornerRadius)
					.stroke(AirShipTheme.accentCyan.opacity(0.45), lineWidth: 1)
			}
		}
	}

	private var peerAvatarBadge: some View {
		PeerEmojiAvatarView(emoji: peer.avatarEmoji, diameter: PeerRadarMetrics.peerAvatarSize)
			.overlay(alignment: .topTrailing) {
				if peer.isTrusted {
					Image(systemName: "heart.fill")
						.font(.system(size: PeerRadarMetrics.trustedBadgeSize))
						.foregroundStyle(AirShipTheme.accentHeart)
						.offset(x: 3, y: -2)
				}
			}
			.overlay(alignment: .topLeading) {
				if peer.isOwnAccountDevice {
					Image(systemName: "iphone")
						.font(.system(size: PeerRadarMetrics.trustedBadgeSize))
						.foregroundStyle(AirShipTheme.accentCyan)
						.offset(x: -3, y: -2)
				}
			}
	}

	private var peerAccessibilityLabel: String {
		var parts = [radarPeerDisplayLabel(for: peer)]
		if let deviceLabel = radarPeerDeviceLabel(for: peer) {
			parts.append(deviceLabel)
		}

		if peer.isOwnAccountDevice {
			parts.append(
				AirShipLocalization.string("peerRadar.accessibility.myDevice", defaultValue: "my device")
			)
		}

		if peer.isTrusted {
			parts.append(
				AirShipLocalization.string("peerRadar.accessibility.trusted", defaultValue: "trusted")
			)
		}

		return parts.joined(separator: ", ")
	}
}

public struct PeerRadarView: View {
	public let nearbyPeers: [PeerBridgeModel]
	public let onSelectPeer: ((PeerBridgeModel) -> Void)?

	public init(
		nearbyPeers: [PeerBridgeModel],
		onSelectPeer: ((PeerBridgeModel) -> Void)? = nil
	) {
		self.nearbyPeers = nearbyPeers
		self.onSelectPeer = onSelectPeer
	}

	public var body: some View {
		ZStack {
			SonarRingsCanvas()
			SonarPulseLayer()
			BlimpLogoView(size: PeerRadarMetrics.centerLogoSize)
			orbitalPeerNodes
		}
		.frame(width: PeerRadarMetrics.canvasSize, height: PeerRadarMetrics.canvasSize)
		.animation(.spring(duration: 0.35, bounce: 0.2), value: nearbyPeers)
	}

	private var orbitalPeerNodes: some View {
		ForEach(Array(nearbyPeers.enumerated()), id: \.element.id) { peerIndex, peer in
			OrbitalPeerNodeView(
				peer: peer,
				offset: orbitalPeerOffset(
					atIndex: peerIndex,
					totalCount: nearbyPeers.count,
					primaryRadius: PeerRadarMetrics.primaryOrbitRadius,
					secondaryRadius: PeerRadarMetrics.secondaryOrbitRadius,
					primaryRingCapacity: PeerRadarMetrics.primaryRingCapacity
				),
				onSelectPeer: onSelectPeer
			)
		}
	}
}
