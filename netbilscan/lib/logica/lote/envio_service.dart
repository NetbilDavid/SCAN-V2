// Serviço de envio de imagens — galeria/câmera → ZIP → API.
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../server/server_api.dart';

class EnvioService {
  final ServerApi api;
  final _picker = ImagePicker();

  EnvioService({required this.api});

  /// Abre a galeria para seleção de múltiplas imagens.
  /// Retorna null se o usuário cancelou.
  Future<List<XFile>?> selecionarImagens() async {
    final imagens = await _picker.pickMultiImage(
      imageQuality: 95,
      requestFullMetadata: false,
    );
    if (imagens.isEmpty) return null;
    return imagens;
  }

  /// Captura uma única foto com a câmera via image_picker.
  /// Retorna null se o usuário cancelou.
  Future<XFile?> capturarFoto() async {
    return _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 95,
      requestFullMetadata: false,
    );
  }

  /// Envia uma única imagem JPEG direto para a API.
  Future<Map<String, dynamic>> enviarFoto(XFile foto) async {
    final bytes = await foto.readAsBytes();
    return api.enviarLote(bytes, contentType: 'image/jpeg');
  }

  /// Empacota várias imagens (XFile) em um ZIP e envia.
  Future<Map<String, dynamic>> enviarImagens(List<XFile> imagens) async {
    if (imagens.length == 1) {
      return enviarFoto(imagens.first);
    }
    final caminhos = imagens.map((x) => x.path).toList();
    return enviarCaminhos(caminhos);
  }

  /// Empacota várias imagens (caminhos diretos) em um ZIP e envia.
  Future<Map<String, dynamic>> enviarCaminhos(List<String> caminhos) async {
    if (caminhos.length == 1) {
      final bytes = await File(caminhos.first).readAsBytes();
      return api.enviarLote(bytes, contentType: 'image/jpeg');
    }
    final zip = await _criarZipDeCaminhos(caminhos);
    return api.enviarLote(zip);
  }

  Future<Uint8List> _criarZipDeCaminhos(List<String> caminhos) async {
    final archive = Archive();
    for (var i = 0; i < caminhos.length; i++) {
      final caminho = caminhos[i];
      final bytes = await File(caminho).readAsBytes();
      final ext = p.extension(caminho).toLowerCase();
      final nome = 'folha_${(i + 1).toString().padLeft(3, '0')}$ext';
      archive.addFile(ArchiveFile(nome, bytes.length, bytes));
    }
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }
}
