import SwiftUI

// -----------------------------------------------------------------------------
// 1. Constants & Value Types
// -----------------------------------------------------------------------------

public struct OrbitalPeerOffset: Equatable, Sendable {
	public let horizontal: CGFloat
	public let vertical: CGFloat

	public init(horizontal: CGFloat, vertical: CGFloat) {
		self.horizontal = horizontal
		self.vertical = vertical
	}
}

private enum ReceiveRadarMetrics {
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
	static let peerAvatarSize: CGFloat = 30
	static let trustedBadgeSize: CGFloat = 11
	static let pulseCycleSeconds: TimeInterval = 2.8
	static let pulseMinRadiusScale: CGFloat = 0.17
	static let pulseMaxRadiusScale: CGFloat = 0.48
	static let pulseMaxOpacity: Double = 0.36
	static let pulseWaveOffsets: [Double] = [0.0, 0.5]
}

// -----------------------------------------------------------------------------
// 2. Pure Geometry & Animation Helpers
// -----------------------------------------------------------------------------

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

// -----------------------------------------------------------------------------
// 3. Sonar & Orbital Subviews
// -----------------------------------------------------------------------------

private struct SonarRingsCanvas: View {
	var body: some View {
		Canvas { graphicsContext, canvasSize in
			let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
			let minSide = min(canvasSize.width, canvasSize.height)
			drawCenterGlow(in: &graphicsContext, center: center, minSide: minSide)
			drawRing(in: &graphicsContext, center: center, radius: minSide * ReceiveRadarMetrics.innerRingScale, alpha: 0.24, width: 1.0)
			drawRing(in: &graphicsContext, center: center, radius: minSide * ReceiveRadarMetrics.middleRingScale, alpha: 0.16, width: 1.25)
			drawRing(in: &graphicsContext, center: center, radius: minSide * ReceiveRadarMetrics.outerRingScale, alpha: 0.10, width: 1.5)
		}
	}

	private func drawCenterGlow(in graphicsContext: inout GraphicsContext, center: CGPoint, minSide: CGFloat) {
		let glowRadius = minSide * ReceiveRadarMetrics.innerRingScale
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
			for waveOffset in ReceiveRadarMetrics.pulseWaveOffsets {
				let progress = sonarPulseProgress(
					elapsedSeconds: elapsedSeconds,
					cycleDuration: ReceiveRadarMetrics.pulseCycleSeconds,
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
		let scaleSpan = ReceiveRadarMetrics.pulseMaxRadiusScale - ReceiveRadarMetrics.pulseMinRadiusScale
		let radiusScale = ReceiveRadarMetrics.pulseMinRadiusScale + (scaleSpan * CGFloat(progress))
		let radius = minSide * radiusScale
		let opacity = ReceiveRadarMetrics.pulseMaxOpacity * (1.0 - progress)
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

	var body: some View {
		VStack(spacing: 3) {
			peerAvatarBadge
			Text(peer.displayAlias)
				.font(.caption2.weight(.medium))
				.foregroundStyle(AirShipTheme.textPrimary)
				.lineLimit(1)
		}
		.frame(maxWidth: ReceiveRadarMetrics.peerNodeMaxWidth)
		.padding(.horizontal, 8)
		.padding(.vertical, 6)
		.glassEffect(.regular, in: .rect(cornerRadius: ReceiveRadarMetrics.peerNodeCornerRadius))
		.offset(x: offset.horizontal, y: offset.vertical)
		.accessibilityElement(children: .combine)
		.accessibilityLabel(peerAccessibilityLabel)
		.transition(.scale.combined(with: .opacity))
	}

	private var peerAvatarBadge: some View {
		Image(systemName: "person.crop.circle.fill")
			.font(.system(size: ReceiveRadarMetrics.peerAvatarSize))
			.foregroundStyle(AirShipTheme.accentCyan)
			.overlay(alignment: .topTrailing) {
				if peer.isTrusted {
					Image(systemName: "heart.fill")
						.font(.system(size: ReceiveRadarMetrics.trustedBadgeSize))
						.foregroundStyle(AirShipTheme.accentHeart)
						.offset(x: 3, y: -2)
				}
			}
	}

	private var peerAccessibilityLabel: String {
		peer.isTrusted ? "\(peer.displayAlias), trusted" : peer.displayAlias
	}
}

// -----------------------------------------------------------------------------
// 4. Composite Sonar Radar View
// -----------------------------------------------------------------------------

public struct ReceiveRadarView: View {
	public let nearbyPeers: [PeerBridgeModel]

	public init(nearbyPeers: [PeerBridgeModel]) {
		self.nearbyPeers = nearbyPeers
	}

	public var body: some View {
		ZStack {
			SonarRingsCanvas()
			SonarPulseLayer()
			BlimpLogoView(size: ReceiveRadarMetrics.centerLogoSize)
			orbitalPeerNodes
		}
		.frame(width: ReceiveRadarMetrics.canvasSize, height: ReceiveRadarMetrics.canvasSize)
		.animation(.spring(duration: 0.35, bounce: 0.2), value: nearbyPeers)
	}

	private var orbitalPeerNodes: some View {
		ForEach(Array(nearbyPeers.enumerated()), id: \.element.id) { peerIndex, peer in
			OrbitalPeerNodeView(
				peer: peer,
				offset: orbitalPeerOffset(
					atIndex: peerIndex,
					totalCount: nearbyPeers.count,
					primaryRadius: ReceiveRadarMetrics.primaryOrbitRadius,
					secondaryRadius: ReceiveRadarMetrics.secondaryOrbitRadius,
					primaryRingCapacity: ReceiveRadarMetrics.primaryRingCapacity
				)
			)
		}
	}
}
