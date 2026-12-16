# ADR 0051: WebRTC for live frames, existing Relay for room control

## Decision

The browser attempts one WebRTC DataChannel between the host and each capable guest. The Worker stays connected for room membership, selection, host migration, signaling and reliable messages such as chat, purchases, damage, camp events and control. The Worker forwards signaling only through the existing authenticated room DIRECT route; it does not have to interpret SDP or change the Protobuf Relay v1 schema. Guests without a direct line to each other continue to see each other through Relay.

The primary real-time payloads are STATE (hero position) and WORLD (authoritative host snapshot). The direct channel is binary, negotiated as unordered and without retransmissions. On unavailability, congestion, closure or absence of an application-level PONG for 2.5 seconds, use the same WebSocket session and same gameplay receiver instead. The host retries negotiation; no leave/join or change of authority is required after a P2P failure. Losing the Worker socket itself uses the existing room reconnect path. The browser can opt out with p2p=0; native clients without a WebRTC extension and older clients use Relay. No TURN service or paid Cloudflare product is provisioned. STUN finds candidate addresses; peers can see addresses used for a direct connection.

## Payloads

The existing CAMP-Z PROFILE advertises optional hybrid version 1 and rtc support; the game and Relay versions stay unchanged. Unknown profile fields are ignored by older clients. These extra CAMP-Z message kinds begin with one kind byte followed by the listed Protobuf fields. Over WebSocket this entire payload is carried by the existing Relay v1 envelope. No user profile, resume token or room credentials are sent through the direct channel.

- 9 (signaling): operation[1]=offer/answer/ICE, generation[2], SDP or ICE string[3], ICE media ID[4] and index[5]. Always targeted via Relay. Only host offers, and only its guest answers; stale generations and out-of-room signaling are rejected.
- 10 (live frame): original STATE or WORLD kind[1], monotonic sequence[2], original payload bytes[3]. Applied only if newer for this sender and kind, on either route. WORLD is accepted only from the current host. If several recipients need fallback, one broadcast avoids running into Relay's per-connection rate limit; any duplicate at a direct recipient is ignored.
- 11 (probe): ping or pong[1], matching timestamp nonce[2]. Probed through the active game path, not the Worker-only heartbeat. Host badge reports the highest current measured RTT among its guests, with MIXED if only some guest links use P2P. No number appears until a game-path sample arrives.

## Verification

Run check-hybrid-transport.gd for compatibility, routing, duplicate/out-of-order rejection and fallback RTT. Run two local browser peers and a Relay-only peer with an isolated Universal Relay instance. Compare RTT over both routes, close the DataChannel mid-run, and verify unchanged room code and ongoing world frames. Test reproducibility across unlike ISPs requires two real devices on those networks; loopback checks do not predict Kazakhstan mobile NAT or Warsaw RTT.
