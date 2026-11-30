import 'dart:async';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:gal/gal.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  List<CameraDescription> cameras = [];
  try {
    cameras = await availableCameras();
  } catch (_) {
    // Sem câmera disponível: o app abre mesmo assim e mostra erro depois.
  }
  runApp(MeuApp(cameras: cameras));
}

class MeuApp extends StatelessWidget {
  final List<CameraDescription> cameras;
  const MeuApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Meu Teleprompter',
      theme: ThemeData.dark(),
      home: TelaPrincipal(cameras: cameras),
      debugShowCheckedModeBanner: false,
    );
  }
}

class TelaPrincipal extends StatefulWidget {
  final List<CameraDescription> cameras;
  const TelaPrincipal({super.key, required this.cameras});

  @override
  State<TelaPrincipal> createState() => _TelaPrincipalState();
}

class _TelaPrincipalState extends State<TelaPrincipal> {
  CameraController? _controladorCamera;
  bool _gravando = false;
  bool _cameraPronta = false;
  bool _usarCameraFrontal = true;

  final TextEditingController _controladorTexto = TextEditingController();
  double _velocidade = 2.0;
  double _tamanhoFonte = 30.0;
  bool _mostrarLeitura = false;
  final ScrollController _scroll = ScrollController();
  Timer? _timerRolagem;

  @override
  void initState() {
    super.initState();
    _inicializarCamera();
  }

  void _mostrarMensagem(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(texto)),
    );
  }

  Future<void> _inicializarCamera() async {
    try {
      if (widget.cameras.isEmpty) {
        _mostrarMensagem('Nenhuma câmera encontrada neste aparelho.');
        return;
      }

      await [Permission.camera, Permission.microphone].request();

      final direcao = _usarCameraFrontal
          ? CameraLensDirection.front
          : CameraLensDirection.back;

      final camEscolhida = widget.cameras.firstWhere(
        (c) => c.lensDirection == direcao,
        orElse: () => widget.cameras.first,
      );

      final controlador = CameraController(
        camEscolhida,
        ResolutionPreset.high,
        enableAudio: true,
      );

      _controladorCamera = controlador;
      await controlador.initialize();

      if (mounted) setState(() => _cameraPronta = true);
    } catch (e) {
      _mostrarMensagem('Erro ao iniciar câmera: $e');
    }
  }

  Future<void> _trocarCamera() async {
    if (_gravando) {
      _mostrarMensagem('Pare a gravação antes de trocar de câmera.');
      return;
    }

    final antigo = _controladorCamera;
    setState(() {
      _cameraPronta = false;
      _controladorCamera = null;
      _usarCameraFrontal = !_usarCameraFrontal;
    });
    await antigo?.dispose();
    await _inicializarCamera();
  }

  Future<void> _iniciarPararGravacao() async {
    final controlador = _controladorCamera;
    if (controlador == null || !controlador.value.isInitialized) {
      _mostrarMensagem('A câmera ainda não está pronta.');
      return;
    }

    try {
      if (_gravando) {
        final arquivo = await controlador.stopVideoRecording();
        setState(() => _gravando = false);

        final temAcesso = await Gal.hasAccess();
        if (!temAcesso) {
          await Gal.requestAccess();
        }
        await Gal.putVideo(arquivo.path);

        _mostrarMensagem('✅ Vídeo salvo na galeria!');
      } else {
        await controlador.startVideoRecording();
        setState(() => _gravando = true);
      }
    } catch (e) {
      setState(() => _gravando = false);
      _mostrarMensagem('Erro na gravação: $e');
    }
  }

  void _iniciarRolagem() {
    _timerRolagem?.cancel();
    _timerRolagem = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) {
        if (_scroll.hasClients && mounted && _mostrarLeitura) {
          final novaPosicao = _scroll.offset + _velocidade;
          if (novaPosicao >= _scroll.position.maxScrollExtent) {
            _scroll.jumpTo(0);
          } else {
            _scroll.jumpTo(novaPosicao);
          }
        }
      },
    );
  }

  void _pararRolagem() {
    _timerRolagem?.cancel();
  }

  void _iniciarLeitura() {
    if (_controladorTexto.text.trim().isEmpty) {
      _mostrarMensagem('Digite seu texto primeiro!');
      return;
    }
    setState(() => _mostrarLeitura = true);
    _iniciarRolagem();
  }

  void _pararLeitura() {
    _pararRolagem();
    setState(() => _mostrarLeitura = false);
  }

  @override
  void dispose() {
    _timerRolagem?.cancel();
    _controladorCamera?.dispose();
    _controladorTexto.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_mostrarLeitura) {
      return Scaffold(
        appBar: AppBar(title: const Text('📜 Meu Teleprompter')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              TextField(
                controller: _controladorTexto,
                maxLines: 8,
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(
                  hintText: 'Cole seu texto aqui...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              Text('Velocidade: ${_velocidade.toStringAsFixed(1)}'),
              Slider(
                value: _velocidade,
                min: 0.5,
                max: 6.0,
                onChanged: (v) => setState(() => _velocidade = v),
              ),
              Text('Tamanho da letra: ${_tamanhoFonte.toInt()}'),
              Slider(
                value: _tamanhoFonte,
                min: 20,
                max: 48,
                onChanged: (v) => setState(() => _tamanhoFonte = v),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _iniciarLeitura,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.all(18),
                    backgroundColor: Colors.green,
                    textStyle: const TextStyle(fontSize: 19),
                  ),
                  child: const Text('▶️ Abrir Câmera e Texto'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (_cameraPronta &&
              _controladorCamera != null &&
              _controladorCamera!.value.isInitialized)
            Positioned.fill(
              child: Transform.scale(
                scaleX: _usarCameraFrontal ? -1 : 1,
                child: CameraPreview(_controladorCamera!),
              ),
            ),
          Positioned(
            bottom: 100,
            left: 0,
            right: 0,
            height: 350,
            child: Container(
              color: const Color.fromRGBO(0, 0, 0, 0.65),
              padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 15),
              child: SingleChildScrollView(
                controller: _scroll,
                child: Text(
                  _controladorTexto.text,
                  style: TextStyle(
                    fontSize: _tamanhoFonte,
                    color: Colors.white,
                    height: 1.7,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 30,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back,
                      color: Colors.white, size: 32),
                  onPressed: _gravando ? null : _pararLeitura,
                ),
                FloatingActionButton(
                  backgroundColor: _gravando ? Colors.red : Colors.white,
                  onPressed: _iniciarPararGravacao,
                  child: Icon(
                    _gravando ? Icons.stop : Icons.fiber_manual_record,
                    color: _gravando ? Colors.white : Colors.red,
                    size: 30,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.flip_camera_ios,
                      color: Colors.white, size: 32),
                  onPressed: _trocarCamera,
                ),
              ],
            ),
          ),
          if (_gravando)
            Positioned(
              top: 40,
              left: 20,
              child: Row(
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('Gravando...',
                      style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
