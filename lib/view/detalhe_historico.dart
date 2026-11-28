import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fl_chart/fl_chart.dart';

class DetalheHistorico extends StatefulWidget {
  final String vacaId;

  const DetalheHistorico({super.key, required this.vacaId});

  @override
  State<DetalheHistorico> createState() => _DetalheHistoricoState();
}

class _DetalheHistoricoState extends State<DetalheHistorico> {
  final _leiteController = TextEditingController();
  final _obsController = TextEditingController();
  final _litrosMesController = TextEditingController();
  final _anoMesController = TextEditingController();

  bool _editandoLeite = false;
  bool _editandoObs = false;
  bool _editandoPais = false;
  bool _editandoFilhos = false;
  bool _salvandoPais = false;
  bool _salvandoFilhos = false;

  String? _paiId;
  String? _maeId;
  bool _paiNaoCadastrado = false;
  bool _maeNaoCadastrado = false;
  List<String> _filhosIds = [];
  List<String> _filhosNaoCadastrados = [];
  bool _relacoesInicializadas = false;

  static const String _naoCadastrado = '__nao_cadastrado__';

  @override
  void dispose() {
    _leiteController.dispose();
    _obsController.dispose();
    _litrosMesController.dispose();
    _anoMesController.dispose();
    super.dispose();
  }

  String? get _usuarioId => FirebaseAuth.instance.currentUser?.uid;

  String _calcularIdade(String? dataNascimento) {
    if (dataNascimento == null || dataNascimento.isEmpty) {
      return 'Não informada';
    }

    try {
      final partes = dataNascimento.split('/');
      if (partes.length != 3) return 'Data inválida';

      final nascimento = DateTime(
        int.parse(partes[2]),
        int.parse(partes[1]),
        int.parse(partes[0]),
      );

      final hoje = DateTime.now();
      int anos = hoje.year - nascimento.year;
      int meses = hoje.month - nascimento.month;

      if (meses < 0 || (meses == 0 && hoje.day < nascimento.day)) {
        anos--;
        meses += 12;
      }

      return '$anos anos e $meses meses';
    } catch (_) {
      return 'Data inválida';
    }
  }

  void _carregarEstadoRelacoes(Map<String, dynamic> dados) {
    _paiId = dados['paiId'] as String?;
    _maeId = dados['maeId'] as String?;
    _paiNaoCadastrado = dados['paiNaoCadastrado'] == true;
    _maeNaoCadastrado = dados['maeNaoCadastrado'] == true;

    final paisAntigos = (dados['pais'] ?? '').toString().trim();

    if (_paiId == null &&
        _maeId == null &&
        !_paiNaoCadastrado &&
        !_maeNaoCadastrado &&
        paisAntigos.isNotEmpty) {
      _paiNaoCadastrado = true;
    }

    final filhos = dados['filhosIds'];
    _filhosIds = filhos is List
        ? filhos.map((e) => e.toString()).toList()
        : <String>[];

    final filhosAntigos =
        dados['filhosNaoCadascados'] ?? dados['filhosNaoCadastrados'];

    _filhosNaoCadastrados = filhosAntigos is List
        ? filhosAntigos.map((e) => e.toString()).toList()
        : <String>[];
  }

  Future<void> _salvarPais() async {
    setState(() => _salvandoPais = true);

    try {
      final paisTexto = [
        if (_paiNaoCadastrado) 'Pai não cadastrado',
        if (_paiId != null) 'Pai selecionado',
        if (_maeNaoCadastrado) 'Mãe não cadastrada',
        if (_maeId != null) 'Mãe selecionada',
      ].join(', ');

      await FirebaseFirestore.instance
          .collection('vacas')
          .doc(widget.vacaId)
          .update({
        'paiId': _paiNaoCadastrado ? null : _paiId,
        'maeId': _maeNaoCadastrado ? null : _maeId,
        'paiNaoCadastrado': _paiNaoCadastrado,
        'maeNaoCadastrado': _maeNaoCadastrado,
        'pais': paisTexto,
        'dataAtualizacao': FieldValue.serverTimestamp(),
      });

      _mensagem('Pais do animal atualizados.');
    } catch (e) {
      _mensagem('Não foi possível salvar os pais: $e', erro: true);
    } finally {
      if (mounted) setState(() => _salvandoPais = false);
    }
  }

  Future<void> _selecionarFilhos(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> animais,
  ) async {
    final resultado = await showDialog<_ResultadoFilhos>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogSelecionarFilhos(
        animais: animais,
        selecionadosIniciais: _filhosIds,
        nomesExternosIniciais: _filhosNaoCadastrados,
      ),
    );

    if (!mounted || resultado == null) return;

    setState(() {
      _filhosIds = resultado.idsInternos;
      _filhosNaoCadastrados = _normalizarNomesExternos(
        resultado.nomesExternos,
      );
    });
  }

  List<String> _normalizarNomesExternos(String texto) {
    final nomes = texto
        .split(RegExp(r'[,;\n\r]+'))
        .map((nome) => nome.trim().replaceAll(RegExp(r'\s+'), ' '))
        .where((nome) => nome.isNotEmpty);

    final unicos = <String>[];
    final vistos = <String>{};

    for (final nome in nomes) {
      if (vistos.add(nome.toLowerCase())) unicos.add(nome);
    }
    return unicos;
  }

  Future<void> _salvarFilhos() async {
    if (!mounted || _salvandoFilhos) return;
    setState(() => _salvandoFilhos = true);

    try {
      final nomes = <String>[];
      final usuarioId = _usuarioId;

      if (usuarioId != null && _filhosIds.isNotEmpty) {
        final snapshots = await Future.wait(
          _filhosIds.map(
            (id) => FirebaseFirestore.instance
                .collection('vacas')
                .doc(id)
                .get(),
          ),
        );

        for (final doc in snapshots) {
          if (doc.exists && doc.data()?['usuarioId'] == usuarioId) {
            final nome = (doc.data()?['nome'] ?? 'Sem nome').toString();
            final brinco = (doc.data()?['brinco'] ?? '--').toString();
            nomes.add('$nome (brinco $brinco)');
          }
        }
      }

      final nomesExternosNormalizados = _normalizarNomesExternos(
        _filhosNaoCadastrados.join(','),
      );
      nomes.addAll(nomesExternosNormalizados);

      await FirebaseFirestore.instance
          .collection('vacas')
          .doc(widget.vacaId)
          .update({
        'filhosIds': _filhosIds,
        'filhosNaoCadastrados': nomesExternosNormalizados,
        'filhos': nomes.isEmpty ? '' : nomes.join(', '),
        'dataAtualizacao': FieldValue.serverTimestamp(),
      });

      _mensagem('Histórico de filhos atualizado.');
    } catch (e) {
      _mensagem('Não foi possível salvar os filhos: $e', erro: true);
    } finally {
      if (mounted) setState(() => _salvandoFilhos = false);
    }
  }

  bool _ehTouro(Map<String, dynamic> dados) {
    final tipo = (dados['tipoAnimal'] ?? dados['tipo'] ?? dados['sexo'] ?? '').toString().trim().toLowerCase();
    return tipo.contains('touro') || tipo == 'macho' || tipo == 'boi';
  }

  Future<void> _registrarProducaoMensal(Map<String, dynamic> dados) async {
    final litros = double.tryParse(_litrosMesController.text.trim().replaceAll(',', '.'));
    final mesAno = _anoMesController.text.trim();
    if (litros == null || litros < 0 || !RegExp(r'^\d{2}/\d{4}$').hasMatch(mesAno)) {
      _mensagem('Informe mês/ano no formato MM/AAAA e uma quantidade válida de litros.', erro: true);
      return;
    }
    final mes = int.tryParse(mesAno.substring(0, 2)) ?? 0;
    if (mes < 1 || mes > 12) {
      _mensagem('O mês deve estar entre 01 e 12.', erro: true);
      return;
    }
    try {
      final ref = FirebaseFirestore.instance.collection('vacas').doc(widget.vacaId);
      final snap = await ref.get();
      final raw = snap.data()?['historicoProducaoLeite'];
      final registros = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      final novo = <String, dynamic>{'mesAno': mesAno, 'litros': litros, 'encerrado': true};
      final indice = registros.indexWhere((r) => r['mesAno']?.toString() == mesAno);
      if (indice >= 0) { registros[indice] = novo; } else { registros.add(novo); }
      registros.sort((a, b) => (a['mesAno'] ?? '').toString().split('/').reversed.join().compareTo((b['mesAno'] ?? '').toString().split('/').reversed.join()));
      await ref.update({'historicoProducaoLeite': registros, 'producao_leite_mes': litros, 'dataAtualizacao': FieldValue.serverTimestamp()});
      _litrosMesController.clear();
      _anoMesController.clear();
      _mensagem('Mês encerrado. Você já pode registrar outro mês.');
    } catch (e) { _mensagem('Não foi possível registrar a produção: $e', erro: true); }
  }

  Widget _secaoProducaoMensal(Map<String, dynamic> dados) {
    final raw = dados['historicoProducaoLeite'];
    final registros = raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
    registros.sort((a, b) => (b['mesAno'] ?? '').toString().compareTo((a['mesAno'] ?? '').toString()));
    return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Produção de leite por mês', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.purple)),
      const SizedBox(height: 8),
      TextField(controller: _anoMesController, keyboardType: TextInputType.datetime, decoration: const InputDecoration(labelText: 'Mês e ano (MM/AAAA)', hintText: 'Ex.: 10/2026', border: OutlineInputBorder())),
      const SizedBox(height: 8),
      TextField(controller: _litrosMesController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Quantidade em litros', border: OutlineInputBorder())),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: Colors.purple, foregroundColor: Colors.white), onPressed: () => _registrarProducaoMensal(dados), icon: const Icon(Icons.check_circle_outline), label: const Text('Encerrar mês e registrar'))),
      const SizedBox(height: 8),
      const Text('Meses registrados', style: TextStyle(fontWeight: FontWeight.bold)),
      if (registros.isEmpty) const Text('Nenhum mês registrado ainda.'),
      ...registros.map((r) { final v = r['litros'] is num ? (r['litros'] as num).toDouble() : double.tryParse((r['litros'] ?? '0').toString()) ?? 0.0; return ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text((r['mesAno'] ?? 'Não informado').toString()), trailing: Text('${v.toStringAsFixed(1)} L')); }),
    ])));
  }

  Widget _buildDetalheTouro(Map<String, dynamic> dados, List<QueryDocumentSnapshot<Map<String, dynamic>>> animais) {
    final nome = (dados['nome'] ?? 'Touro').toString();
    final brinco = (dados['brinco'] ?? '--').toString();
    final usuarioId = _usuarioId;
    final rawFilhos = dados['filhosIds'];
    final filhosIds = rawFilhos is List ? rawFilhos.map((e) => e.toString()).toList() : <String>[];
    final rawExternos = dados['filhosNaoCadastrados'] ?? dados['filhosNaoCadascados'];
    final filhosExternos = rawExternos is List ? rawExternos.map((e) => e.toString()).toList() : <String>[];
    return SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Center(child: Column(children: [Image.asset('assets/img/touro.png', width: 90, height: 90, fit: BoxFit.contain, errorBuilder: (c,e,s) => const Icon(Icons.pets, size: 80, color: Colors.purple)), const SizedBox(height: 8), Text(nome, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.purple)), Text('Brinco Nº: $brinco', style: TextStyle(color: Colors.purple.shade700, fontSize: 16))])),
      const SizedBox(height: 16),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Inseminações deste touro', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.purple)),
        const SizedBox(height: 8),
        if (usuarioId == null) const Text('Usuário não autenticado.') else StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: FirebaseFirestore.instance.collection('inseminacoes').where('usuarioId', isEqualTo: usuarioId).snapshots(), builder: (context, snap) {
          if (snap.hasError) return const Text('Não foi possível carregar as inseminações.');
          if (!snap.hasData) return const LinearProgressIndicator();
          final touroNomeComBrinco = '$nome (Brinco: $brinco)';
          final regs = snap.data!.docs.where((d) { final x=d.data(); return x['touroId']?.toString()==widget.vacaId || (x['touro'] ?? '').toString()==touroNomeComBrinco || (x['touro'] ?? '').toString()==nome; }).toList();
          int sucesso=0, falha=0;
          for (final reg in regs) { final id=(reg.data()['vacaId'] ?? '').toString(); final vacas=animais.where((a)=>a.id==id).toList(); if(vacas.isEmpty) continue; final dadosVaca=vacas.first.data(); final touroAtual=dadosVaca['ultimoTouroId']?.toString(); if(touroAtual != null && touroAtual.isNotEmpty && touroAtual != widget.vacaId) continue; final status=(dadosVaca['status'] ?? '').toString().toLowerCase(); if(status=='prenhe') sucesso++; else if(status=='vazia') falha++; }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Total de inseminações: ${regs.length}'), Text('Sucesso (prenhez confirmada): $sucesso'), Text('Falha (vazia confirmada): $falha'), const SizedBox(height: 4), const Text('Os resultados refletem a situação reprodutiva atual das vacas inseminadas.')]);
        }),
      ]))),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Filhos registrados', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.purple)),
        const SizedBox(height: 8),
        if (filhosIds.isEmpty && filhosExternos.isEmpty) const Text('Nenhum filho registrado até o momento.'),
        ...filhosIds.map((id) { final achado=animais.where((a)=>a.id==id).toList(); final texto=achado.isEmpty ? 'Animal não disponível' : '${achado.first.data()['nome'] ?? 'Sem nome'} (brinco ${achado.first.data()['brinco'] ?? '--'})'; return Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('• $texto')); }),
        ...filhosExternos.map((n)=>Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('• $n (fora da propriedade)'))),
        Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => setState(() => _editandoFilhos=true), icon: const Icon(Icons.edit), label: const Text('Editar filhos'))),
        if (_editandoFilhos) ...[
          TextButton.icon(onPressed: () => _selecionarFilhos(animais.where((a)=>a.id!=widget.vacaId).toList()), icon: const Icon(Icons.checklist), label: const Text('Selecionar animais ou outros')),
          Align(alignment: Alignment.centerRight, child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [IconButton(onPressed: () async { await _salvarFilhos(); if(mounted) setState(()=>_editandoFilhos=false); }, icon: const Icon(Icons.check, color: Colors.green)), IconButton(onPressed: ()=>setState(()=>_editandoFilhos=false), icon: const Icon(Icons.close, color: Colors.red))])),
        ],
      ]))),
    ]));
  }

    Future<void> _salvarCampo(String campo, String valor) async {
    try {
      dynamic valorSalvo = valor.trim();

      if (campo == 'producao_leite_mes') {
        valorSalvo =
            double.tryParse(valor.trim().replaceAll(',', '.'));

        if (valorSalvo == null || valorSalvo < 0) {
          _mensagem('Informe uma produção válida em litros.', erro: true);
          return;
        }
      }

      await FirebaseFirestore.instance
          .collection('vacas')
          .doc(widget.vacaId)
          .update({
        campo: valorSalvo,
        'dataAtualizacao': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;

      setState(() {
        if (campo == 'producao_leite_mes') _editandoLeite = false;
        if (campo == 'observacoes') _editandoObs = false;
      });

      _mensagem('Informação atualizada.');
    } catch (e) {
      _mensagem('Não foi possível salvar: $e', erro: true);
    }
  }

  void _mensagem(String texto, {bool erro = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(texto),
        backgroundColor: erro ? Colors.red : Colors.green,
      ),
    );
  }

  Widget _campoEditavel({
    required String titulo,
    required TextEditingController controller,
    required bool editando,
    required VoidCallback aoEditar,
    required VoidCallback aoSalvar,
    required ValueChanged<bool> aoMudarEdicao,
    String? sufixo,
    int maxLinhas = 1,
    TextInputType? teclado,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Colors.purple,
          ),
        ),
        const SizedBox(height: 5),
        Row(
          crossAxisAlignment: maxLinhas > 1
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                readOnly: !editando,
                maxLines: maxLinhas,
                keyboardType: teclado,
                decoration: InputDecoration(
                  hintText: titulo == 'Área de Observações'
                      ? 'Escreva anotações importantes sobre o animal...'
                      : 'Informe o valor',
                  border: maxLinhas > 1
                      ? const OutlineInputBorder()
                      : const UnderlineInputBorder(),
                  suffixText: sufixo,
                ),
              ),
            ),
            if (!editando)
              IconButton(
                tooltip: 'Editar',
                icon: Icon(Icons.edit, color: Colors.grey.shade700),
                onPressed: aoEditar,
              )
            else ...[
              IconButton(
                tooltip: 'Salvar',
                icon: const Icon(Icons.check, color: Colors.green),
                onPressed: aoSalvar,
              ),
              IconButton(
                tooltip: 'Cancelar edição',
                icon: const Icon(Icons.close, color: Colors.red),
                onPressed: () => aoMudarEdicao(false),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _gerarSugestaoDescarte(
    double producaoMedia,
    int partosFalhos,
  ) {
    final manter = producaoMedia >= 15.0 && partosFalhos <= 1;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: manter ? Colors.green.shade50 : Colors.red.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: manter ? Colors.green : Colors.red),
      ),
      child: Row(
        children: [
          Icon(
            manter ? Icons.check_circle : Icons.warning,
            color: manter ? Colors.green : Colors.red,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              manter
                  ? 'Sugestão: manter no rebanho se boa produtividade média e histórico reprodutivo favorável.'
                  : 'Sugestão: avaliar descarte se baixa produção ou histórico reprodutivo desfavorável.',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: manter ? Colors.green.shade900 : Colors.red.shade900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  DateTime? _mesAnoParaData(dynamic valor) {
    final texto = (valor ?? '').toString().trim();
    final partes = texto.split('/');
    if (partes.length != 2) return null;
    final mes = int.tryParse(partes[0]);
    final ano = int.tryParse(partes[1]);
    if (mes == null || ano == null || mes < 1 || mes > 12) return null;
    return DateTime(ano, mes);
  }

  String _rotuloMes(DateTime data) {
    const meses = ['Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun',
      'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez'];
    return '${meses[data.month - 1]}/${data.year.toString().substring(2)}';
  }

  Widget _graficoProducaoMensal(Map<String, dynamic> dados) {
    final raw = dados['historicoProducaoLeite'];
    final registros = raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e))
            .map((e) {
              final data = _mesAnoParaData(e['mesAno']);
              final litros = e['litros'] is num
                  ? (e['litros'] as num).toDouble()
                  : double.tryParse((e['litros'] ?? '').toString().replaceAll(',', '.'));
              if (data == null || litros == null || litros < 0) return null;
              return {'data': data, 'litros': litros};
            }).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];

    registros.sort((a, b) => (a['data'] as DateTime).compareTo(b['data'] as DateTime));

    if (registros.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Registre a produção de pelo menos um mês para visualizar a evolução do animal.'),
        ),
      );
    }

    final valores = registros.map((e) => (e['litros'] as double)).toList();
    final maior = valores.reduce((a, b) => a > b ? a : b);
    final maxY = maior <= 0 ? 10.0 : maior * 1.2;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Evolução da produção leiteira',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.purple)),
            const SizedBox(height: 4),
            Text('Comparação mensal do mesmo animal (litros)',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const SizedBox(height: 18),
            SizedBox(
              height: 230,
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: maxY,
                  gridData: FlGridData(show: true, drawVerticalLine: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true, reservedSize: 42,
                        getTitlesWidget: (v, meta) => Text(v.toInt().toString(),
                            style: const TextStyle(fontSize: 10)),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true, reservedSize: 34,
                        interval: registros.length > 6 ? (registros.length / 5).ceilToDouble() : 1,
                        getTitlesWidget: (v, meta) {
                          final i = v.toInt();
                          if (i < 0 || i >= registros.length) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_rotuloMes(registros[i]['data'] as DateTime),
                                style: const TextStyle(fontSize: 9)),
                          );
                        },
                      ),
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipItems: (spots) => spots.map((spot) {
                        final item = registros[spot.x.toInt()];
                        return LineTooltipItem(
                          '${_rotuloMes(item['data'] as DateTime)}\n${(item['litros'] as double).toStringAsFixed(1)} L',
                          const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        );
                      }).toList(),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: List.generate(registros.length,
                          (i) => FlSpot(i.toDouble(), valores[i])),
                      isCurved: true,
                      color: Colors.purple,
                      barWidth: 3,
                      dotData: FlDotData(show: true),
                      belowBarData: BarAreaData(show: true, color: Colors.purple.withOpacity(0.12)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _graficoReprodutivoMensal(Map<String, dynamic> dados) {
    final raw = dados['historicoToques'];
    final registros = raw is List ? raw.whereType<Map>().toList() : <Map>[];
    final Map<DateTime, Map<String, int>> porMes = {};

    for (final registro in registros) {
      final dataRaw = registro['dataToque'] ?? registro['data'] ?? registro['dataExameToque'];
      DateTime? data;
      if (dataRaw is Timestamp) {
        final d = dataRaw.toDate();
        data = DateTime(d.year, d.month);
      } else if (dataRaw is DateTime) {
        data = DateTime(dataRaw.year, dataRaw.month);
      } else {
        final texto = (dataRaw ?? '').toString().trim();
        final iso = DateTime.tryParse(texto);
        if (iso != null) {
          data = DateTime(iso.year, iso.month);
        } else {
          final partes = texto.split('/');
          if (partes.length == 3) {
            final d = int.tryParse(partes[0]);
            final m = int.tryParse(partes[1]);
            final y = int.tryParse(partes[2]);
            if (d != null && m != null && y != null && m >= 1 && m <= 12) {
              data = DateTime(y, m);
            }
          }
        }
      }
      if (data == null) continue;

      final resultado = (registro['resultado'] ?? registro['statusResultado'] ?? '').toString().toLowerCase();
      final sucesso = registro['resultado'] == true ||
          resultado.contains('prenhe') || resultado.contains('sucesso');
      final falha = registro['resultado'] == false ||
          resultado.contains('vazia') || resultado.contains('falha');
      if (!sucesso && !falha) continue;

      porMes.putIfAbsent(data, () => {'sucesso': 0, 'falha': 0});
      porMes[data]![sucesso ? 'sucesso' : 'falha'] =
          (porMes[data]![sucesso ? 'sucesso' : 'falha'] ?? 0) + 1;
    }

    final meses = porMes.keys.toList()..sort();
    if (meses.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Ainda não há exames de toque com data e resultado suficientes para gerar a evolução reprodutiva mensal.'),
        ),
      );
    }

    final maior = meses.fold<int>(0, (atual, mes) {
      final valores = porMes[mes]!;
      final total = (valores['sucesso'] ?? 0) + (valores['falha'] ?? 0);
      return total > atual ? total : atual;
    });

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Acompanhamento reprodutivo mensal',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.purple)),
            const SizedBox(height: 4),
            Text('Resultados dos exames do mesmo animal',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const SizedBox(height: 10),
            const Wrap(spacing: 16, children: [
              _LegendaParto(cor: Colors.green, texto: 'Prenhez confirmada'),
              _LegendaParto(cor: Colors.red, texto: 'Sem prenhez confirmada'),
            ]),
            const SizedBox(height: 14),
            SizedBox(
              height: 240,
              child: BarChart(
                BarChartData(
                  minY: 0,
                  maxY: (maior + 1).toDouble(),
                  alignment: BarChartAlignment.spaceAround,
                  gridData: FlGridData(show: true, drawVerticalLine: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true, reservedSize: 28, interval: 1,
                        getTitlesWidget: (v, meta) => Text(v.toInt().toString(),
                            style: const TextStyle(fontSize: 10)),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true, reservedSize: 36,
                        getTitlesWidget: (v, meta) {
                          final i = v.toInt();
                          if (i < 0 || i >= meses.length) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_rotuloMes(meses[i]),
                                style: const TextStyle(fontSize: 9)),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(meses.length, (i) {
                    final item = porMes[meses[i]]!;
                    return BarChartGroupData(x: i, barsSpace: 4, barRods: [
                      BarChartRodData(toY: (item['sucesso'] ?? 0).toDouble(),
                          color: Colors.green, width: 10, borderRadius: BorderRadius.circular(3)),
                      BarChartRodData(toY: (item['falha'] ?? 0).toDouble(),
                          color: Colors.red, width: 10, borderRadius: BorderRadius.circular(3)),
                    ]);
                  }),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final item = porMes[meses[group.x]]!;
                        final valor = rodIndex == 0 ? item['sucesso'] : item['falha'];
                        return BarTooltipItem(
                          '${_rotuloMes(meses[group.x])}\n${rodIndex == 0 ? 'Prenhe' : 'Vazia'}: $valor',
                          const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cartaoHistoricoToques(Map<String, dynamic> dados) {
    final raw = dados['historicoToques'];
    final registros = raw is List ? raw.whereType<Map>().toList() : <Map>[];
    int sucesso = 0;
    int falha = 0;
    for (final registro in registros) {
      final resultado = registro['resultado'];
      if (resultado == true || resultado.toString().toLowerCase() == 'prenhe' || resultado.toString().toLowerCase() == 'sucesso') {
        sucesso++;
      } else if (resultado == false || resultado.toString().toLowerCase() == 'vazia' || resultado.toString().toLowerCase() == 'falha') {
        falha++;
      }
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Histórico de toques', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.purple)),
            const SizedBox(height: 8),
            Text('Total de toques registrados: ${registros.length}'),
            Text('Toques com prenhez confirmada: $sucesso'),
            Text('Toques sem prenhez confirmada: $falha'),
            if (registros.isEmpty)
              const Text('Os exames anteriores não possuem histórico individual salvo. Os próximos exames serão contabilizados.'),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final usuarioId = _usuarioId;

    if (usuarioId == null) {
      return const Scaffold(
        body: Center(child: Text('Usuário não autenticado.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Meu Rebanho Leiteiro',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: Colors.purple,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('vacas')
            .doc(widget.vacaId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Erro ao carregar o histórico.'),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.purple),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(child: Text('Registro não encontrado.'));
          }

          final dados = snapshot.data!.data()!;

          if (dados['usuarioId'] != usuarioId) {
            return const Center(
              child: Text(
                'Você não tem permissão para visualizar este animal.',
              ),
            );
          }

          if (!_editandoLeite) {
            _leiteController.text =
                (dados['producao_leite_mes'] ?? '').toString();
          }

          if (!_editandoObs) {
            _obsController.text =
                (dados['observacoes'] ?? '').toString();
          }

          if (!_relacoesInicializadas) {
            _carregarEstadoRelacoes(dados);
            _relacoesInicializadas = true;
          }

          final queryAnimais = FirebaseFirestore.instance
              .collection('vacas')
              .where('usuarioId', isEqualTo: usuarioId)
              .snapshots();

          final partosFalhos =
              dados['partos_falhos'] is num ? (dados['partos_falhos'] as num).toInt() : int.tryParse((dados['partos_falhos'] ?? '0').toString()) ?? 0;

          final producaoMedia = double.tryParse(
                _leiteController.text.replaceAll(',', '.'),
              ) ??
              0.0;

          final filhosTexto = (dados['filhos'] ?? '').toString();

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: queryAnimais,
            builder: (context, animaisSnapshot) {
              final todosAnimais = animaisSnapshot.data?.docs ?? [];

              final disponiveis = todosAnimais
                  .where((doc) => doc.id != widget.vacaId)
                  .toList();

              final nomes = {
                for (final doc in todosAnimais)
                  doc.id:
                      '${doc.data()['nome'] ?? 'Sem nome'} (brinco ${doc.data()['brinco'] ?? '--'})',
              };

              if (_ehTouro(dados)) return _buildDetalheTouro(dados, todosAnimais);

              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Column(
                        children: [
                          SizedBox(
                            width: 80,
                            height: 80,
                            child: Image.asset(
                              'assets/img/animal.png',
                              fit: BoxFit.contain,
                              color: Colors.purple,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            (dados['nome'] ?? 'Sem nome').toString(),
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: Colors.purple,
                            ),
                          ),
                          Text(
                            'Brinco Nº: ${dados['brinco'] ?? 'N/A'}',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.purple.shade700,
                            ),
                          ),
                          Text(
                            'Idade: ${_calcularIdade(dados['dataNascimento']?.toString())}',
                            style: const TextStyle(fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 40),
                    const Text(
                      'Genealogia / Pais:',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.purple,
                      ),
                    ),
                    if (!_editandoPais) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Pai: ${_paiNaoCadastrado ? 'Não cadastrado / fora da propriedade' : (_paiId == null ? 'Não informado' : (nomes[_paiId] ?? 'Animal não disponível'))}',
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Mãe: ${_maeNaoCadastrado ? 'Não cadastrada / fora da propriedade' : (_maeId == null ? 'Não informada' : (nomes[_maeId] ?? 'Animal não disponível'))}',
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Editar pais',
                          onPressed: () =>
                              setState(() => _editandoPais = true),
                          icon: const Icon(Icons.edit, color: Colors.grey),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: _paiNaoCadastrado
                            ? _naoCadastrado
                            : (disponiveis.any((doc) => doc.id == _paiId)
                                ? _paiId
                                : null),
                        decoration: const InputDecoration(labelText: 'Pai'),
                        items: [
                          const DropdownMenuItem(
                            value: _naoCadastrado,
                            child: Text(
                              'Não cadastrado / fora da propriedade',
                            ),
                          ),
                          ...disponiveis.map(
                            (doc) => DropdownMenuItem(
                              value: doc.id,
                              child: Text(
                                '${doc.data()['nome'] ?? 'Sem nome'} (brinco ${doc.data()['brinco'] ?? '--'})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (valor) => setState(() {
                          _paiNaoCadastrado = valor == _naoCadastrado;
                          _paiId = _paiNaoCadastrado ? null : valor;
                        }),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: _maeNaoCadastrado
                            ? _naoCadastrado
                            : (disponiveis.any((doc) => doc.id == _maeId)
                                ? _maeId
                                : null),
                        decoration: const InputDecoration(labelText: 'Mãe'),
                        items: [
                          const DropdownMenuItem(
                            value: _naoCadastrado,
                            child: Text(
                              'Não cadastrada / fora da propriedade',
                            ),
                          ),
                          ...disponiveis.map(
                            (doc) => DropdownMenuItem(
                              value: doc.id,
                              child: Text(
                                '${doc.data()['nome'] ?? 'Sem nome'} (brinco ${doc.data()['brinco'] ?? '--'})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (valor) => setState(() {
                          _maeNaoCadastrado = valor == _naoCadastrado;
                          _maeId = _maeNaoCadastrado ? null : valor;
                        }),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            IconButton(
                              tooltip: 'Salvar pais',
                              onPressed: _salvandoPais
                                  ? null
                                  : () async {
                                      await _salvarPais();
                                      if (mounted) {
                                        setState(
                                          () => _editandoPais = false,
                                        );
                                      }
                                    },
                              icon: _salvandoPais
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.check,
                                      color: Colors.green,
                                    ),
                            ),
                            IconButton(
                              tooltip: 'Cancelar',
                              onPressed: () => setState(() {
                                _carregarEstadoRelacoes(dados);
                                _editandoPais = false;
                              }),
                              icon: const Icon(
                                Icons.close,
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Histórico de Filhos:',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.purple,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_filhosIds.isEmpty &&
                        _filhosNaoCadastrados.isEmpty &&
                        filhosTexto.isNotEmpty &&
                        !_editandoFilhos)
                      Text(
                        filhosTexto,
                        style: const TextStyle(fontStyle: FontStyle.italic),
                      ),
                    if (_filhosIds.isEmpty &&
                        _filhosNaoCadastrados.isEmpty &&
                        filhosTexto.isEmpty &&
                        !_editandoFilhos)
                      const Text(
                        'Nenhum filho registrado até o momento.',
                        style: TextStyle(fontStyle: FontStyle.italic),
                      ),
                    if (!_editandoFilhos) ...[
                      ..._filhosIds.map(
                        (id) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '• ${nomes[id] ?? 'Animal não disponível (ID: $id)'}',
                          ),
                        ),
                      ),
                      ..._filhosNaoCadastrados.map(
                        (nome) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text('• $nome (não cadastrado)'),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Editar filhos',
                          onPressed: () =>
                              setState(() => _editandoFilhos = true),
                          icon: const Icon(Icons.edit, color: Colors.grey),
                        ),
                      ),
                    ] else ...[
                      TextButton.icon(
                        onPressed: () => _selecionarFilhos(disponiveis),
                        icon: const Icon(Icons.checklist),
                        label: const Text('Selecionar filhos'),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            IconButton(
                              tooltip: 'Salvar filhos',
                              onPressed: _salvandoFilhos
                                  ? null
                                  : () async {
                                      await _salvarFilhos();
                                      if (mounted) {
                                        setState(
                                          () => _editandoFilhos = false,
                                        );
                                      }
                                    },
                              icon: _salvandoFilhos
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.check,
                                      color: Colors.green,
                                    ),
                            ),
                            IconButton(
                              tooltip: 'Cancelar',
                              onPressed: () => setState(() {
                                _carregarEstadoRelacoes(dados);
                                _editandoFilhos = false;
                              }),
                              icon: const Icon(
                                Icons.close,
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    _secaoProducaoMensal(dados),
                    const SizedBox(height: 12),
                    _graficoProducaoMensal(dados),
                    const SizedBox(height: 16),
                    _campoEditavel(
                      titulo: 'Produção de Leite Deste Mês (Litros)',
                      controller: _leiteController,
                      editando: _editandoLeite,
                      aoEditar: () =>
                          setState(() => _editandoLeite = true),
                      aoSalvar: () => _salvarCampo(
                        'producao_leite_mes',
                        _leiteController.text,
                      ),
                      aoMudarEdicao: (valor) {
                        setState(() {
                          _editandoLeite = valor;
                          if (!valor) {
                            _leiteController.text =
                                (dados['producao_leite_mes'] ?? '').toString();
                          }
                        });
                      },
                      sufixo: 'L',
                      teclado: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _campoEditavel(
                      titulo: 'Área de Observações',
                      controller: _obsController,
                      editando: _editandoObs,
                      aoEditar: () =>
                          setState(() => _editandoObs = true),
                      aoSalvar: () => _salvarCampo(
                        'observacoes',
                        _obsController.text,
                      ),
                      aoMudarEdicao: (valor) {
                        setState(() {
                          _editandoObs = valor;
                          if (!valor) {
                            _obsController.text =
                                (dados['observacoes'] ?? '').toString();
                          }
                        });
                      },
                      maxLinhas: 3,
                    ),
                    const SizedBox(height: 30),
                    _gerarSugestaoDescarte(
                      producaoMedia,
                      partosFalhos,
                    ),
                    const SizedBox(height: 30),
                    const SizedBox(height: 20),
                    _cartaoHistoricoToques(dados),
                    const SizedBox(height: 12),
                    _graficoReprodutivoMensal(dados),

                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}


class _ResultadoFilhos {
  final List<String> idsInternos;
  final String nomesExternos;

  const _ResultadoFilhos({
    required this.idsInternos,
    required this.nomesExternos,
  });
}

class _DialogSelecionarFilhos extends StatefulWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> animais;
  final List<String> selecionadosIniciais;
  final List<String> nomesExternosIniciais;

  const _DialogSelecionarFilhos({
    required this.animais,
    required this.selecionadosIniciais,
    required this.nomesExternosIniciais,
  });

  @override
  State<_DialogSelecionarFilhos> createState() =>
      _DialogSelecionarFilhosState();
}

class _DialogSelecionarFilhosState extends State<_DialogSelecionarFilhos> {
  late final TextEditingController _nomesController;
  late final Set<String> _selecionados;

  @override
  void initState() {
    super.initState();
    _nomesController = TextEditingController(
      text: widget.nomesExternosIniciais.join(', '),
    );
    _selecionados = widget.selecionadosIniciais.toSet();
  }

  @override
  void dispose() {
    _nomesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Selecionar filhos'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.animais.isEmpty)
                const Text(
                  'Não há outros animais cadastrados para selecionar.',
                ),
              ...widget.animais.map((doc) {
                final dados = doc.data();
                final nome = (dados['nome'] ?? 'Sem nome').toString();
                final brinco = (dados['brinco'] ?? '--').toString();
                return CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(nome),
                  subtitle: Text('Brinco: $brinco'),
                  value: _selecionados.contains(doc.id),
                  onChanged: (marcado) {
                    setState(() {
                      if (marcado == true) {
                        _selecionados.add(doc.id);
                      } else {
                        _selecionados.remove(doc.id);
                      }
                    });
                  },
                );
              }),
              const Divider(),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Filhos não cadastrados ou que não estão mais na propriedade',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nomesController,
                maxLines: 3,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'Informe nomes separados por vírgula',
                  helperText: 'Também é possível separar os nomes por linha.',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(
            _ResultadoFilhos(
              idsInternos: _selecionados.toList(),
              nomesExternos: _nomesController.text,
            ),
          ),
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}

class _LegendaParto extends StatelessWidget {
  final Color cor;
  final String texto;

  const _LegendaParto({required this.cor, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: cor,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(texto),
      ],
    );
  }
}