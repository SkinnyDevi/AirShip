import AirShipDomain
import Network

public func makeAirShipTcpParameters() -> NWParameters {
	let tcpOptions = NWProtocolTCP.Options()
	tcpOptions.enableKeepalive = true
	tcpOptions.noDelay = true
	let parameters = NWParameters(tls: nil, tcp: tcpOptions)
	parameters.includePeerToPeer = true
	return parameters
}
