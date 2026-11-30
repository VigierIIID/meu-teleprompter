import 'dart:async';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:gallery_saver/gallery_saver.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cameras = await availableCameras();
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

  Future<void> _inicializarCamera() async {
    try {
      await [Permission.camera, Permission.microphone].request();
      
      final camEscolhida = _usarCameraFrontal
          ? widget.cameras.firstWhere(
              (c) => c.lensDirection == CameraLensDirection.front,
              orElse: () => widget.cameras.first,
            )
          : widget.cameras.firstWhere(
              (c) => c.lensDirection == CameraLensDirection.back,
              orElse: () => widget.cameras.first,
            );

      _controladorCamera = CameraController(
        camEscolhida,
        ResolutionPreset.high,
        enableAudio: true,
      );

      await _controladorCamera!.initialize();
      if (mounted) setState(() => _cameraPronta = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao iniciar câmera: $e')),
        );
      }
    }
  }

  void _trocarCamera() {
    _controladorCamera?.dispose();
    _inicializarCamera();
  }

  Future<void> _iniciarPararGravacao() async {
    if (_gravando) {
      final arquivo = await _controladorCamera!.stopVideoRecording();
      setState(() => _gravando = false);
      
      await GallerySaver.saveVideo(arquivo.path);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ Vídeo salvo na galeria!')),
        );
      }
    } else {
      await _controladorCamera!.startVideoRecording();
      setState(() => _gravando = true);
    }
  }

  void _iniciarRolagem() {
    _timerRolagem?.cancel();
    _timerRolagem = Timer.periodic(
      Duration(milliseconds: (100 ~/ _velocidade).round()),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Digite seu texto primeiro!')),
      );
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
          if (_cameraPronta && _controladorCamera != null)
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
              color: Colors.black.withOpacity(0.65),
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
                  icon: const Icon(Icons.arrow_back, color: Colors.white, size: 32),
                  onPressed: _pararLeitura,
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
                  icon: const Icon(Icons.flip_camera_ios, color: Colors.white, size: 32),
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
                  const Text('Gravando...', style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
