import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iperf/adapter_binding.dart';
import 'package:lan_iperf/app.dart';
import 'package:lan_iperf/discovery.dart';
import 'package:lan_iperf/latency.dart';
import 'package:lan_iperf/model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const device = Device('NAS', '192.168.1.20', 5201);
  const wifi = AdapterBinding('Wi-Fi', '192.168.1.2');

  test('automatic routing keeps the old arguments and history format', () {
    const config = TestConfig(device: device);
    expect(config.arguments(), isNot(contains('-B')));
    expect(config.arguments(), isNot(contains('-4')));
    expect(config.arguments(), isNot(contains('-6')));
    expect(config.toJson(), isNot(contains('binding')));
    expect(TestConfig.fromJson(config.toJson()).binding, isNull);
  });

  test('bound IP survives phases, segments, parallel UDP and JSON export', () {
    const config = TestConfig(
      device: device,
      binding: wifi,
      direction: Direction.downloadThenUpload,
      streams: 4,
      seconds: 99999,
      protocol: Protocol.udp,
      constantLoad: true,
    );
    for (final direction in [Direction.download, Direction.upload]) {
      final part = config.withDirection(direction).withSeconds(86400);
      final args = part.arguments(streaming: true);
      expect(
        args,
        containsAllInOrder(['-4', '-B', wifi.address, '-P', '4', '-u']),
      );
      expect(args, isNot(contains(wifi.name)));
      expect(args.contains('-R'), direction == Direction.download);
      final result = TestResult(part, {
        'end': {
          'sum_received': {'bits_per_second': 2000000},
        },
      });
      expect(
        TestResult.fromJson(jsonDecode(result.exportJson)).config.binding,
        wifi,
      );
    }
  });

  test('IPv6 selects the address family and supplies the link-local scope', () {
    const binding = AdapterBinding('以太网', 'fe80::1234%8');
    const config = TestConfig(
      device: Device('peer', 'fe80::abcd', 5201),
      binding: binding,
    );
    expect(
      config.arguments(),
      containsAllInOrder(['-c', 'fe80::abcd%8', '-6', '-B', binding.address]),
    );
    expect(binding.errorFor('fe80::abcd%9'), isNotNull);
    expect(binding.errorFor('fe80::abcd%8'), isNull);
    expect(binding.errorFor('nas.local'), isNull);
    expect(wifi.errorFor('nas.local'), isNull);
  });

  test('invalid or mismatched bindings never fall back to automatic', () async {
    for (final ip in [
      '0.0.0.0',
      '::',
      'ff02::1',
      'not-an-ip',
      '-R',
      '192.168.1.2%3',
      'fe80::1%bad',
      'fd00::1',
    ]) {
      final binding = AdapterBinding('Ethernet', ip);
      expect(
        () => TestConfig(device: device, binding: binding).arguments(),
        throwsFormatException,
      );
      await expectLater(
        LatencyEngine().run(device, (_) {}, binding: binding, count: 1),
        throwsFormatException,
      );
    }
    expect(wifi.errorFor('fd00::20'), isNotNull);
  });

  test(
    'real latency probes arrive from the specified alternate loopback IP',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final peer = Completer<String>();
      final listener = server.listen((socket) {
        peer.complete(socket.remoteAddress.address);
        socket.destroy();
      });
      try {
        const source = AdapterBinding('loopback', '127.0.0.2');
        final samples = await LatencyEngine().run(
          Device('local', '127.0.0.1', server.port),
          (_) {},
          count: 1,
          binding: source,
        );
        expect(samples.single.ms, isNotNull);
        expect(
          await peer.future.timeout(const Duration(seconds: 2)),
          source.address,
        );
      } finally {
        await listener.cancel();
        await server.close();
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'Windows selection is saved, locked while testing and never silently changed',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'devices': jsonEncode([device.toJson()]),
      });
      var connected = true;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        NetworkDiscovery.channel,
        (call) async => [
          {
            'name': connected ? wifi.name : '另一张网卡',
            'addresses': [
              wifi.address,
              wifi.address,
              'fd00::1',
              '10.0.0.7',
              'invalid',
            ],
          },
          {
            'name': '以太网',
            'addresses': ['10.0.0.3', '10.0.0.7'],
          },
        ],
      );
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(NetworkDiscovery.channel, null),
      );
      await tester.binding.setSurfaceSize(const Size(1280, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final picker = find.byType(DropdownButtonFormField<AdapterBinding>);
      bool canTest() =>
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '开始测速'))
              .onPressed !=
          null;
      bool canProbe() =>
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, '静态延迟测试'),
              )
              .onPressed !=
          null;
      Future<void> choose(String label) async {
        await tester.ensureVisible(picker);
        await tester.tap(picker);
        await tester.pumpAndSettle();
        expect(find.textContaining('10.0.0.7'), findsNothing);
        expect(find.textContaining('invalid'), findsNothing);
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        LanIperfApp(
          latencyEngineFactory: () => LatencyEngine(probe: (_, _) async => 2.5),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('自动（系统路由）'), findsOneWidget);
      await choose('Wi-Fi · fd00::1');
      expect(canTest(), isFalse);
      expect(canProbe(), isFalse);
      expect(find.textContaining('目标是 IPv4'), findsOneWidget);
      await choose(wifi.label);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('testAdapter'), [wifi.name, wifi.address]);
      expect(canTest(), isTrue);
      expect(canProbe(), isTrue);
      await tester.ensureVisible(find.text('静态延迟测试'));
      await tester.tap(find.text('静态延迟测试'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<DropdownButtonFormField<AdapterBinding>>(picker)
            .onChanged,
        isNull,
      );
      expect(find.text('测速网卡：${wifi.label}'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('取消测速'));
      await tester.tap(find.byTooltip('取消测速'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const LanIperfApp());
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButtonFormField<AdapterBinding>>(picker)
            .initialValue,
        wifi,
      );
      connected = false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.textContaining('网卡或 IP 已不可用'), findsOneWidget);
      expect(canProbe(), isFalse);
      expect(canTest(), isFalse);
      await choose('自动（系统路由）');
      expect(prefs.getStringList('testAdapter'), isEmpty);
      expect(canTest(), isTrue);
      expect(canProbe(), isTrue);
      await tester.pumpWidget(const SizedBox());
    },
    skip: !Platform.isWindows,
  );
}
