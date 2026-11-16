import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import '../../core/errors/app_exception.dart';

class HfFileMetadata {
  final int contentLength;
  final String? sha256;

  const HfFileMetadata({
    required this.contentLength,
    this.sha256,
  });
}

class HfClient {
  final Dio _dio;

  HfClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(minutes: 30),
                followRedirects: true,
                maxRedirects: 5,
              ),
            );

  static String resolveUrl(String repo, String file) {
    return 'https://huggingface.co/$repo/resolve/main/$file';
  }

  Map<String, String> _buildHeaders({String? bearerToken, int? rangeStart}) {
    return {
      if (bearerToken != null && bearerToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${bearerToken.trim()}',
      if (rangeStart != null && rangeStart > 0) 'Range': 'bytes=$rangeStart-',
    };
  }

  Future<HfFileMetadata> fetchMetadata({
    required String repo,
    required String file,
    String? bearerToken,
  }) async {
    final url = resolveUrl(repo, file);
    try {
      final response = await _dio.head<void>(
        url,
        options: Options(
          headers: _buildHeaders(bearerToken: bearerToken),
          validateStatus: (status) => status != null && status < 400,
        ),
      );
      final lenHeader = response.headers.value('x-linked-size') ??
          response.headers.value(Headers.contentLengthHeader);
      final shaHeader = response.headers.value('x-linked-etag')?.replaceAll('"', '');
      final size = int.tryParse(lenHeader ?? '') ?? 0;
      return HfFileMetadata(
        contentLength: size,
        sha256: (shaHeader != null && shaHeader.length == 64) ? shaHeader : null,
      );
    } on DioException catch (e) {
      throw _mapDioError(e, repo);
    }
  }

  /// Downloads or resumes downloading a `.gguf.part` file using HTTP Range headers.
  Future<void> downloadResumable({
    required String repo,
    required String file,
    required File partFile,
    String? bearerToken,
    CancelToken? cancelToken,
    required void Function(int downloadedBytes, int totalBytes) onProgress,
  }) async {
    final url = resolveUrl(repo, file);
    int existingBytes = 0;
    if (await partFile.exists()) {
      existingBytes = await partFile.length();
    } else {
      await partFile.parent.create(recursive: true);
    }

    try {
      final response = await _dio.get<ResponseBody>(
        url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: _buildHeaders(
            bearerToken: bearerToken,
            rangeStart: existingBytes > 0 ? existingBytes : null,
          ),
        ),
      );

      final isPartial = response.statusCode == 206;
      final contentLength = int.tryParse(
            response.headers.value(Headers.contentLengthHeader) ?? '0',
          ) ??
          0;
      final totalBytes =
          isPartial ? existingBytes + contentLength : contentLength;

      final raf = await partFile.open(
        mode: isPartial ? FileMode.append : FileMode.write,
      );
      int received = isPartial ? existingBytes : 0;

      try {
        await for (final chunk in response.data!.stream) {
          await raf.writeFrom(chunk);
          received += chunk.length;
          onProgress(received, totalBytes);
        }
      } finally {
        await raf.close();
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        throw const LoriException(
          code: 'DOWNLOAD_PAUSED',
          messagePt: 'Download pausado.',
        );
      }
      throw _mapDioError(e, repo);
    }
  }

  static Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  LoriException _mapDioError(DioException e, String repo) {
    final status = e.response?.statusCode;
    if (status == 401 || status == 403) {
      return LoriException(
        code: 'HF_AUTH_REQUIRED',
        messagePt:
            'Acesso negado ($status) ao modelo $repo. Configure seu Token do Hugging Face nas Configurações e aceite os termos da licença na página do modelo.',
        cause: e,
      );
    }
    if (status == 404) {
      return LoriException(
        code: 'HF_NOT_FOUND',
        messagePt: 'Arquivo do modelo não encontrado no Hugging Face ($repo).',
        cause: e,
      );
    }
    return LoriException(
      code: 'NETWORK_ERROR',
      messagePt:
          'Sem conexão com a internet ou falha na rede ao acessar o Hugging Face.',
      cause: e,
    );
  }
}
