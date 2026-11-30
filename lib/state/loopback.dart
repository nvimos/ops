/// Loopback hosts the connect screen and the status bar treat as local.
bool isLoopbackHost(String host) {
  var h = host.trim().toLowerCase();
  if (h.startsWith('[') && h.endsWith(']')) h = h.substring(1, h.length - 1);
  if (h == 'localhost' || h == '::1') return true;
  // 127.0.0.0/8 is loopback; keep the check pure (no DNS).
  final m = RegExp(r'^127(?:\.\d{1,3}){3}$').firstMatch(h);
  if (m != null) {
    final parts = h.split('.').map(int.tryParse).toList();
    if (parts.length == 4 && parts.every((p) => p != null && p >= 0 && p <= 255)) return true;
  }
  return false;
}

/// Host part of `host:port` or `[host]:port`; empty when [address] has no host.
String hostOfAddress(String address) {
  final a = address.trim();
  if (a.startsWith('[')) {
    final end = a.indexOf(']');
    if (end > 1) return a.substring(1, end);
  }
  final i = a.lastIndexOf(':');
  if (i <= 0) return a;
  return a.substring(0, i);
}

/// True when [address] names a loopback host (port ignored).
bool isLoopbackAddress(String address) => isLoopbackHost(hostOfAddress(address));

/// Recent only keeps loopback Neovim addresses; a remote one is a one-shot connection.
bool shouldRememberNvimAddress(String address) => isLoopbackAddress(address);