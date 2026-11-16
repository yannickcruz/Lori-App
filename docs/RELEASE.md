# Guia de Release e Assinatura (`RELEASE.md`)

## 1. Keystore de Assinatura (Fora do Repositório)

Nunca commite arquivos `.jks`, `.keystore` ou `key.properties` (já bloqueados no `.gitignore`).

1. Gere sua chave de upload:
   ```bash
   keytool -genkey -v -keystore ~/lori-release-key.jks -keyalg RSA -keysize 2048 -validity 10000 -alias lori
   ```
2. Crie o arquivo `android/key.properties` (ignorado pelo Git):
   ```properties
   storePassword=<SUA_SENHA>
   keyPassword=<SUA_SENHA>
   keyAlias=lori
   storeFile=C:/caminho/fora/do/repo/lori-release-key.jks
   ```
   *(Se `android/key.properties` não existir localmente, o Gradle assina o build `release` com a chave de debug para permitir testes imediatos em aparelho físico).*

## 2. Comandos de Build Release (Com Ofuscação)

- **APK Release (`arm64-v8a`)**:
  ```bash
  flutter build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=debug-info/
  ```
- **Android App Bundle (AAB para Play Store)**:
  ```bash
  flutter build appbundle --release --obfuscate --split-debug-info=debug-info/
  ```
