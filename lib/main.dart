import 'dart:async';
import 'dart:math' as math;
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

  // Controle do prompter
  bool _rolando = false; // true = texto passando, false = pausado
  bool _tocando = false; // true = dedo na tela (segura a rolagem)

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

  // ---------------------------------------------------------------- CÂMERA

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

  // --------------------------------------------------------------- PROMPTER

  void _iniciarTimer() {
    _timerRolagem?.cancel();
    _timerRolagem = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) {
        if (!mounted || !_mostrarLeitura || !_rolando || _tocando) return;
        if (!_scroll.hasClients) return;

        final maximo = _scroll.position.maxScrollExtent;
        final novaPosicao = _scroll.offset + _velocidade;

        if (novaPosicao >= maximo) {
          // Chegou no fim: para (não volta ao início sozinho).
          _scroll.jumpTo(maximo);
          setState(() => _rolando = false);
        } else {
          _scroll.jumpTo(novaPosicao);
        }
      },
    );
  }

  void _alternarPausa() {
    // Se estiver no fim e apertar play, recomeça do início.
    if (!_rolando && _scroll.hasClients) {
      final noFim =
          _scroll.offset >= _scroll.position.maxScrollExtent - 1;
      if (noFim) _scroll.jumpTo(0);
    }
    setState(() => _rolando = !_rolando);
  }

  // Quanto pular ao voltar/avançar: cerca de 3 linhas de texto.
  double get _passoPulo => _tamanhoFonte * 1.7 * 3;

  void _voltarTexto() {
    if (!_scroll.hasClients) return;
    final alvo = math.max(0.0, _scroll.offset - _passoPulo);
    _scroll.animateTo(
      alvo,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  void _avancarTexto() {
    if (!_scroll.hasClients) return;
    final alvo = math.min(
      _scroll.position.maxScrollExtent,
      _scroll.offset + _passoPulo,
    );
    _scroll.animateTo(
      alvo,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  void _irParaInicio() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
    );
  }

  void _mudarVelocidade(double delta) {
    setState(() {
      _velocidade = (_velocidade + delta).clamp(0.5, 6.0).toDouble();
    });
  }

  void _iniciarLeitura() {
    if (_controladorTexto.text.trim().isEmpty) {
      _mostrarMensagem('Digite seu texto primeiro!');
      return;
    }
    setState(() {
      _mostrarLeitura = true;
      _rolando = true;
    });
    // Garante que o texto comece do topo.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    _iniciarTimer();
  }

  void _pararLeitura() {
    _timerRolagem?.cancel();
    setState(() {
      _rolando = false;
      _mostrarLeitura = false;
    });
  }

  @override
  void dispose() {
    _timerRolagem?.cancel();
    _controladorCamera?.dispose();
    _controladorTexto.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------- UI

  Widget _botaoControle({
    required IconData icone,
    required VoidCallback onPressed,
    String? dica,
    double tamanho = 28,
    Color cor = Colors.white,
  }) {
    return IconButton(
      icon: Icon(icone, color: cor, size: tamanho),
      onPressed: onPressed,
      tooltip: dica,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    );
  }

  Widget _barraControlesPrompter() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: const BoxDecoration(
        color: Color.fromRGBO(0, 0, 0, 0.55),
        border: Border(top: BorderSide(color: Colors.white24)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _botaoControle(
            icone: Icons.skip_previous,
            dica: 'Início do texto',
            onPressed: _irParaInicio,
          ),
          _botaoControle(
            icone: Icons.fast_rewind,
            dica: 'Voltar um trecho',
            onPressed: _voltarTexto,
          ),
          _botaoControle(
            icone: _rolando ? Icons.pause_circle_filled : Icons.play_circle_fill,
            dica: _rolando ? 'Pausar texto' : 'Continuar texto',
            tamanho: 44,
            cor: _rolando ? Colors.orangeAccent : Colors.greenAccent,
            onPressed: _alternarPausa,
          ),
          _botaoControle(
            icone: Icons.fast_forward,
            dica: 'Avançar um trecho',
            onPressed: _avancarTexto,
          ),
          _botaoControle(
            icone: Icons.remove_circle_outline,
            dica: 'Mais devagar',
            tamanho: 24,
            onPressed: () => _mudarVelocidade(-0.5),
          ),
          Text(
            _velocidade.toStringAsFixed(1),
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          _botaoControle(
            icone: Icons.add_circle_outline,
            dica: 'Mais rápido',
            tamanho: 24,
            onPressed: () => _mudarVelocidade(0.5),
          ),
        ],
      ),
    );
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

          // Painel do texto + controles do prompter
          Positioned(
            bottom: 100,
            left: 0,
            right: 0,
            height: 400,
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    color: const Color.fromRGBO(0, 0, 0, 0.65),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 25, vertical: 15),
                    // Dedo na tela segura o texto; ao soltar, volta a passar
                    // (se não estiver pausado). Arrastar move o texto à mão.
                    child: Listener(
                      onPointerDown: (_) => _tocando = true,
                      onPointerUp: (_) => _tocando = false,
                      onPointerCancel: (_) => _tocando = false,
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
                ),
                _barraControlesPrompter(),
              ],
            ),
          ),

          // Controles da gravação (independentes do texto)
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
