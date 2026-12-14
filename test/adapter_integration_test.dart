import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iperf/adapter_binding.dart';
import 'package:lan_iperf/engine.dart';
import 'package:lan_iperf/model.dart';

void main() {
  final binary = Platform.environment['IPERF_TEST_EXECUTABLE'];
  test(
    'Windows iperf3 actually binds every stream in both phases',
    () async {
      for (final host in ['127.0.0.1', '::1']) {
        final reservation = await ServerSocket.bind(host, 0);
        final port = reservation.port;
        await reservation.close();
        final server = await Process.start(binary!, [
          '-s',
          '-B',
          host,
          '-p',
          '$port',
        ]);
        final output = server.stdout.transform(utf8.decoder).join();
        final errors = server.stderr.transform(utf8.decoder).join();
        final engine = IperfEngine();
        try {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          for (final protocol
              in host == '::1' ? [Protocol.tcp] : Protocol.values) {
            final binding = AdapterBinding(
              'loopback',
              host == '::1' ? host : '127.0.0.2',
            );
            final config = TestConfig(
              device: Device('local', host, port),
              binding: binding,
              protocol: protocol,
              direction: Direction.downloadThenUpload,
              seconds: 1,
              streams: protocol == Protocol.tcp ? 2 : 1,
              constantLoad: true,
              udpMbps: 8,
            );
            final result = await engine
                .run(config, binary, (_) {})
                .timeout(const Duration(seconds: 14));
            for (final direction in ['download', 'upload']) {
              final phase = result.raw['phase_results'][direction];
              final connections = phase['start']['connected'] as List;
              expect(connections, hasLength(config.streams));
              for (final connection in connections) {
                expect(connection['local_host'], binding.address);
              }
            }
            expect(result.uploadMbps, greaterThan(0));
            expect(result.downloadMbps, greaterThan(0));
            await Future<void>.delayed(const Duration(milliseconds: 300));
          }
        } finally {
          await engine.cancel();
          server.kill();
          await server.exitCode;
          await output;
          await errors;
        }
      }
    },
    skip: !Platform.isWindows || binary == null || !File(binary).existsSync(),
    timeout: const Timeout(Duration(seconds: 55)),
  );
}
