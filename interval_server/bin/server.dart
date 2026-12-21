import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mcp_server/mcp_server.dart';

import 'serve_bundle.dart';

/// interval_server — a museum store room's humidity, from a battery sensor.
///
/// A sensor short of battery reports less often to last longer. A screen with
/// a fixed "no reading for 1.5 s means silent" rule would call it dead every
/// few seconds and train the staff to ignore the warning. So every report
/// carries the interval the sensor promises until the next, and the server
/// judges silence against that: three missed intervals. A slowed sensor is
/// shown as reporting slowly, low battery; a sensor that stops altogether is
/// still caught. The screen also counts the false "silent" a fixed 1.5 s rule
/// would have raised. The sensor is `../node/node`, a C stand-in — there is no
/// hardware. The battery and failure buttons stand in for those events and
/// are labelled so.
void main(List<String> args) async {
  // Relative paths below are the server folder's, wherever the server is started from.
  Directory.current = File.fromUri(Platform.script).parent.parent;
  const config = McpServerConfig(
    name: 'Declared Interval',
    version: '1.0.1',
    capabilities: ServerCapabilities(
      tools: ToolsCapability(listChanged: true),
      resources: ResourcesCapability(listChanged: true, subscribe: true),
    ),
  );
  final server = McpServer.createServer(config);
  final room = IntervalServer(server)..register();
  registerBundleUi(server, '../declared_interval.mbd');
  final transport = McpServer.createStdioTransport().get();
  server.connect(transport);
  await room.start('../node/node');
  // A stdio server lives as long as its client: when the client closes
  // the connection, the process ends with it.
  await transport.onClose;
  exit(0);
}

class IntervalServer {
  IntervalServer(this.server);

  final Server server;

  static const _uri = 'museum://store-room/2';
  static const _missed = 3;
  static const _fixedMs = 1500;

  /// The longest interval this room accepts from a sensor. A promise past it
  /// (a firmware fault, a wrong setting) is judged at this ceiling and shown,
  /// so a sensor cannot buy hours of being thought alive.
  static const _ceilingMs = 10000;

  late Process _proc;
  double? _rh;
  var _battery = '?';
  /// The interval the sensor declared, and the one silence is judged against.
  var _declaredMs = 500;
  var _everyMs = 500;

  String _s(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';
  DateTime? _last;
  var _silent = false;
  var _fixedSilent = false;
  var _falseAlarms = 0;
  final _log = <String>[];

  Future<void> start(String path) async {
    _proc = await Process.start(path, const []);
    _proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      final m = jsonDecode(line) as Map;
      final every = (m['every_ms'] as num).toInt();
      if (every != _declaredMs) {
        _log.add('sensor says: next reports every ${_s(every)} (battery ${m['battery']})'
            '${every > _ceilingMs ? ' · longer than the ${_s(_ceilingMs)} this room allows, judged at ${_s(_ceilingMs)}' : ''}');
      }
      _declaredMs = every;
      if (_silent) _log.add('reports again');
      // The fixed rule had called it silent, yet a report came: a false alarm.
      if (_fixedSilent) _falseAlarms++;
      _rh = (m['rh'] as num).toDouble();
      _battery = m['battery'] as String;
      _everyMs = min(every, _ceilingMs);
      _last = DateTime.now();
      _silent = false;
      _fixedSilent = false;
      server.notifyResourceUpdated(_uri);
    });
    Timer.periodic(const Duration(milliseconds: 100), (_) => _check());
  }

  void _check() {
    if (_last == null) return;
    final gap = DateTime.now().difference(_last!).inMilliseconds;
    if (!_fixedSilent && gap > _fixedMs) _fixedSilent = true;
    if (!_silent && gap > _everyMs * _missed) {
      _silent = true;
      final which = _declaredMs > _ceilingMs ? "intervals at the room's ceiling" : 'promised intervals';
      _log.add('SILENT · no report for $_missed $which (${_s(_everyMs * _missed)})');
      server.notifyResourceUpdated(_uri);
    }
  }

  Map<String, Object> state() => {
        'rh': _rh == null ? 'waiting for the sensor' : '${_rh!.toStringAsFixed(1)} % RH',
        'status': _silent
            ? 'SENSOR SILENT · last value not trusted'
            : _declaredMs > _ceilingMs
                ? 'declared interval too long · ${_s(_declaredMs)}, judged at ${_s(_ceilingMs)}'
                : (_battery == 'low' ? 'reporting slowly · every ${_s(_everyMs)} · battery low' : 'reporting · every ${_s(_everyMs)}'),
        'silent': _silent,
        'fixed': 'a fixed 1.5 s rule would have called it silent $_falseAlarms times when it was not',
        'log': [for (final l in _log) {'line': l}],
        'rule': 'Silent = no report for $_missed of the intervals the sensor itself declared, at most ${_s(_ceilingMs)} each',
        'source': 'C stand-in battery sensor, no hardware',
      };

  void register() {
    server.addResource(
      uri: _uri,
      name: 'Store room 2',
      description: 'Humidity, the sensor\'s declared interval and silence',
      mimeType: 'application/json',
      handler: (uri, params) async => ReadResourceResult(contents: [
        ResourceContentInfo(uri: _uri, mimeType: 'application/json', text: jsonEncode(state())),
      ]),
    );
    server.addTool(
      name: 'room.state',
      description: 'The room, as the resource shows it',
      inputSchema: const {'type': 'object', 'properties': {}},
      handler: (args) async => CallToolResult(content: [TextContent(text: jsonEncode(state()))]),
    );
    for (final (name, cmd, what) in [
      ('room.lowbat', 'lowbat', 'Stand-in: the sensor battery runs low'),
      ('room.fail', 'fail', 'Stand-in: the sensor stops reporting'),
      ('room.badfw', 'badfw', 'Stand-in: faulty firmware promises a report only every 3600 s'),
    ]) {
      server.addTool(
        name: name,
        description: what,
        inputSchema: const {'type': 'object', 'properties': {}},
        handler: (args) async {
          _proc.stdin.writeln(cmd);
          return CallToolResult(content: [TextContent(text: jsonEncode(state()))]);
        },
      );
    }
  }
}
