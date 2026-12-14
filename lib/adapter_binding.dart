import 'dart:io';

/// Windows iperf3 binds an IP, not a friendly interface name. Keep both so
/// a saved selection cannot silently follow an address to another interface.
class AdapterBinding {
  const AdapterBinding(this.name, this.address);

  final String name;
  final String address;
  String get label => '$name · $address';
  bool get ipv6 => address.contains(':');

  Map<String, String> toJson() => {'name': name, 'address': address};
  factory AdapterBinding.fromJson(Map<String, dynamic> data) =>
      AdapterBinding(data['name'] as String, data['address'] as String);

  @override
  bool operator ==(Object other) =>
      other is AdapterBinding && name == other.name && address == other.address;

  @override
  int get hashCode => Object.hash(name, address);

  String? errorFor(String host) {
    final parts = address.split('%');
    final local = InternetAddress.tryParse(parts.first);
    if (local == null ||
        local.isMulticast ||
        local == InternetAddress.anyIPv4 ||
        local == InternetAddress.anyIPv6 ||
        (parts.length > 1 &&
            (!ipv6 ||
                !local.isLinkLocal ||
                parts.length != 2 ||
                !RegExp(r'^[1-9]\d*$').hasMatch(parts.last)))) {
      return '测速网卡的本机 IP 无效，请重新选择';
    }
    final target = InternetAddress.tryParse(host.split('%').first);
    if (target != null && local.type != target.type) {
      return ipv6 ? '目标是 IPv4，请选 IPv4 地址或自动' : '目标是 IPv6，请选 IPv6 地址或自动';
    }
    if (parts.length == 2 &&
        host.contains('%') &&
        host.split('%').last != parts.last) {
      return '目标 IPv6 作用域与测速网卡不一致';
    }
    return null;
  }

  String targetHost(String host) {
    if (address.contains('%') &&
        !host.contains('%') &&
        host.contains(':') &&
        InternetAddress.tryParse(host)?.isLinkLocal == true) {
      return '$host%${address.split('%').last}';
    }
    return host;
  }
}
