# LAN 测速 v1.3.8 · Windows 指定网卡

Windows 同时连接网线和 Wi-Fi 时，可以在 **测速设置 → 测速网卡** 选择网卡及本机 IP，保持目标设备不变，对比两条连接。选择“自动（系统路由）”即可恢复原来的行为。

- TCP、UDP、上传、下载、多连接和分段测速都使用所选源 IP。静态和负载下的 TCP 延迟探测也使用同一地址。
- 支持 IPv4 和 IPv6。上次选择会保留；网卡断开、地址变更或地址类型不匹配时会提示重新选择。网卡名和 IP 随结果写入历史和导出的 JSON。
- 只影响本机主动发起的测试，不修改系统路由、服务端监听或设备搜索。所选网络必须能到达目标；同一局域网内建议先用对端的局域网 IP 和实际服务端口测试。

## 下载

- `lan-iperf-windows.zip`：Windows x64 完整包，解压后运行 `lan_iperf.exe`，保留所有 DLL、data 和 licenses。
- `lan-iperf-source.zip`：对应版本完整项目源码。
- `SHA256SUMS.txt`：下载文件校验值。
- 本次仅更新 Windows。[Android 继续使用 v1.3.7 测试 APK](https://github.com/wliked69/lan-iperf/releases/download/v1.3.7/lan-iperf-android-debug.apk)，无需升级。

## 验证范围

Windows 本地静态分析和 63 项测试通过，包含真实 iperf3 的 IPv4/IPv6 回环测试、源地址核对和网卡失效处理。未进行两台物理设备之间的有线、无线对比实测。Windows Cygwin 服务端的 UDP 多流兼容性限制仍然存在。
