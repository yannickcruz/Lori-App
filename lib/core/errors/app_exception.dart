class LoriException implements Exception {
  final String messagePt;
  final String code;
  final Object? cause;

  const LoriException({
    required this.messagePt,
    required this.code,
    this.cause,
  });

  @override
  String toString() => 'LoriException($code): $messagePt';
}
