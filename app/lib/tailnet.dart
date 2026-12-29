/// Whether [host] is a machine in somebody's tailnet: only reached while
/// Tailscale is connected on this device, too.
bool inTailnet(String host) => host.toLowerCase().endsWith('.ts.net');
