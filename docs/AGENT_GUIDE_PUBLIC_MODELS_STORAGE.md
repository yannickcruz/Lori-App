# AGENT_GUIDE — Armazenamento de Modelos em Pasta Própria Acessível (`Lori/models`)

> **Objetivo:** Alterar o local de armazenamento dos arquivos `.gguf` do diretório interno privado do app (`/data/user/0/br.dev.lori.lori/app_flutter/models/`) para uma **pasta própria visível no Gerenciador de Arquivos** do Android — **`Armazenamento interno/Lori/models`** (`/storage/emulated/0/Lori/models`) — **sem utilizar a pasta `Download/`**, preservando o banco SQLite (`lori_db.sqlite`) no armazenamento interno privado, garantindo compatibilidade POSIX com `llama.cpp` (`llamadart`), migração automática de modelos já baixados e reconexão de arquivos copiados manualmente.
>
> **Regra de execução:** Execute **uma etapa por vez, em ordem**. Ao final de cada etapa, valide com `dart analyze` (**0 problemas**) e `flutter test` (**100% verde**), realizando **1 commit atômico** em inglês (Conventional Commits).

---

## 1. Contexto Técnico e Decisão de Pasta (Android Scoped Storage + `llama.cpp`)

### Por que a pasta atual não aparece no Gerenciador de Arquivos
Atualmente, `ModelManager._getModelsDir()` (`lib/domain/model_manager.dart:30-40`) usa `getApplicationDocumentsDirectory()`, que resolve no Android para `/data/user/0/br.dev.lori.lori/app_flutter/models/`. Esse diretório é isolado pelo sandbox do Android e invisível para gerenciadores de arquivos comuns.

### Por que escolher `/storage/emulated/0/Lori/models/`
1. **Pasta própria e visível:** aparece diretamente na raiz do armazenamento interno no Gerenciador de Arquivos como **`Lori > models`**, sem misturar arquivos na pasta `Download/`.
2. **Compatibilidade total com `llamadart` / `llama.cpp`:** o runtime nativo C++ abre modelos por caminho POSIX real (`fopen` / `mmap`) e não aceita URIs `content://` do SAF/MediaStore. Em `/storage/emulated/0/Lori/models/`, tanto `dart:io File` quanto `llamadart` acessam o `.gguf` diretamente.
3. **Por que não `Android/data/br.dev.lori.lori/files/models/`:** a partir do Android 11 (API 30+), os gerenciadores de arquivos padrão do sistema bloqueiam/ocultam o conteúdo de `Android/data/`.
4. **Persistência entre reinstalações:** arquivos em `/storage/emulated/0/Lori/models/` **não são apagados** quando o usuário desinstala/reinstala o APK, e o usuário pode copiar modelos `.gguf` manualmente pelo PC ou gerenciador de arquivos.
5. **Requisito de permissão no Android:**
   - **Android 11+ (API 30+):** acesso POSIX direto em pasta própria na raiz (`/storage/emulated/0/Lori/models/`) exige a permissão **`MANAGE_EXTERNAL_STORAGE`** (*Acesso a todos os arquivos*), já suportada pelo pacote `permission_handler: ^13.0.2` presente no `pubspec.yaml`.
   - **Android 8–10 (API 26–29):** exige `READ_EXTERNAL_STORAGE` e `WRITE_EXTERNAL_STORAGE` (com `android:maxSdkVersion="29"` e `android:requestLegacyExternalStorage="true"` para API 29).
   - **Nota de distribuição:** `MANAGE_EXTERNAL_STORAGE` é padrão em apps de LLM local distribuídos via APK/sideload/F-Droid; caso o app seja publicado futuramente na Google Play Store, essa política precisará ser revisada (documentar em `docs/DECISIONS.md`).
6. **O que NÃO muda:** o banco `lori_db.sqlite` (`lib/data/db/app_database.dart:148`) **permanece** em `getApplicationDocumentsDirectory()` por segurança, desempenho e integridade transacional do SQLite.

---

## 2. Regras Obrigatórias de Engenharia

1. **Não adicione novas dependências desnecessárias:** `permission_handler`, `device_info_plus`, `path_provider` e `path` **já estão** no `pubspec.yaml`.
2. **Idioma:** UI, diálogos explicativos e mensagens de erro em **português do Brasil (`pt-BR`)**; código, Dartdoc (`///`) e commits em **inglês**.
3. **Design System:** use exclusivamente `LoriTokens` e `LoriTypography`.
4. **Testabilidade:** injete abstrações de permissão/diretório no `ModelStorageService` para que todos os testes unitários e de widget rodem em diretórios temporários (`Directory.systemTemp`), sem depender de permissões nativas do Android.
5. **Segurança na migração entre partições:** no Android, `File.rename()` entre `/data/user/0/...` e `/storage/emulated/0/...` pode lançar `FileSystemException` (`EXDEV` — cross-device link). Sempre faça fallback seguro: **copiar para `.part` → verificar tamanho → renomear no destino → apagar origem**.

---

## 3. Plano de Implementação (Etapa por Etapa)

---

### Etapa 1 — Permissões Android e `ModelStorageService`

#### Objetivo
Declarar as permissões necessárias no Android e criar um serviço dedicado responsável por resolver, criar e validar permissões da pasta pública `Lori/models`.

#### Arquivos a criar / alterar
- `android/app/src/main/AndroidManifest.xml`
- `lib/data/storage/model_storage_service.dart` *(novo)*
- `lib/core/di/app_providers.dart`
- `test/model_storage_service_test.dart` *(novo)*

#### O que fazer
1. **`android/app/src/main/AndroidManifest.xml`:**
   - Adicionar as permissões de armazenamento externo:
     ```xml
     <!-- Public Lori/models folder access for offline GGUF models -->
     <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE" />
     <uses-permission
         android:name="android.permission.READ_EXTERNAL_STORAGE"
         android:maxSdkVersion="29" />
     <uses-permission
         android:name="android.permission.WRITE_EXTERNAL_STORAGE"
         android:maxSdkVersion="29" />
     ```
   - Na tag `<application>`, adicionar `android:requestLegacyExternalStorage="true"` (necessário para acesso POSIX no Android 10 / API 29).
2. **Criar `lib/data/storage/model_storage_service.dart`:**
   - Definir constante pública:
     - `static const String publicAndroidModelsPath = '/storage/emulated/0/Lori/models';`
     - `static const String displayPathPt = 'Armazenamento interno/Lori/models';`
   - Definir `enum StoragePermissionResult { granted, denied, permanentlyDenied }`.
   - Criar classe `ModelStorageService` com construtor testável aceitando resolvers opcionais:
     - `final Future<Directory> Function()? publicDirResolver;`
     - `final Future<Directory> Function()? legacyDirResolver;`
     - `final Future<bool> Function()? hasPermissionOverride;`
     - `final Future<StoragePermissionResult> Function()? requestPermissionOverride;`
   - Implementar métodos documentados com Dartdoc (`///`):
     - `Future<bool> hasStoragePermission()`:
       - Se `hasPermissionOverride != null`, delegar.
       - Se `!Platform.isAndroid`, retornar `true`.
       - Obter `sdkInt` via `DeviceInfoPlugin().androidInfo`:
         - Se `sdkInt >= 30`: retornar `await Permission.manageExternalStorage.isGranted`.
         - Caso contrário (API 26–29): retornar `await Permission.storage.isGranted`.
     - `Future<StoragePermissionResult> requestStoragePermission()`:
       - Se `requestPermissionOverride != null`, delegar.
       - Se `!Platform.isAndroid`, retornar `StoragePermissionResult.granted`.
       - Para `sdkInt >= 30`: chamar `await Permission.manageExternalStorage.request()`.
       - Para `sdkInt < 30`: chamar `await Permission.storage.request()`.
       - Mapear `isGranted` → `granted`, `isPermanentlyDenied` → `permanentlyDenied`, senão `denied`.
     - `Future<Directory> getPublicModelsDirectory({bool ensureExists = true})`:
       - Se `publicDirResolver != null`, usa-o.
       - Se `Platform.isAndroid`: usa `Directory(publicAndroidModelsPath)`.
       - Caso contrário (desktop/host): usa `Directory(p.join((await getApplicationDocumentsDirectory()).path, 'Lori', 'models'))`.
       - Quando `ensureExists == true`: cria o diretório recursivamente (`create(recursive: true)`) e garante a presença de um arquivo vazio `.nomedia` dentro da pasta (impede o MediaScanner do Android de indexar arquivos `.gguf` gigantes, mantendo a pasta 100% visível no Gerenciador de Arquivos).
     - `Future<Directory> getLegacyPrivateModelsDirectory()`:
       - Retorna `<getApplicationDocumentsDirectory()>/models` (ou `legacyDirResolver!()`).
     - `Future<Directory> resolveWritableModelsDirectory()`:
       - Verifica `hasStoragePermission()`. Se `false`, lança `LoriException(code: 'STORAGE_PERMISSION_DENIED', messagePt: 'Permissão de armazenamento necessária para salvar os modelos em "Armazenamento interno/Lori/models". Conceda o acesso para continuar.')`.
       - Retorna `await getPublicModelsDirectory(ensureExists: true)`.
3. **`lib/core/di/app_providers.dart`:**
   - Registrar `final modelStorageServiceProvider = Provider<ModelStorageService>((ref) => ModelStorageService());`.
4. **Testes (`test/model_storage_service_test.dart`):**
   - Testar criação automática da pasta e do arquivo `.nomedia`.
   - Testar que `resolveWritableModelsDirectory()` retorna o diretório quando a permissão está concedida e lança `LoriException` com código `'STORAGE_PERMISSION_DENIED'` quando negada.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add android/app/src/main/AndroidManifest.xml lib/data/storage/model_storage_service.dart lib/core/di/app_providers.dart test/model_storage_service_test.dart
  git commit -m "feat(storage): add public Lori/models directory resolver and Android storage permissions"
  ```

---

### Etapa 2 — Integração no `ModelManager`, Migração Automática e Reconexão de `.gguf` em Disco

#### Objetivo
Fazer o `ModelManager` baixar, gerenciar e excluir modelos diretamente na pasta própria `Lori/models`, migrar automaticamente modelos já baixados da pasta privada antiga e detectar arquivos `.gguf` já presentes na pasta `Lori/models` (após reinstalação ou cópia manual).

#### Arquivos a alterar
- `lib/domain/model_manager.dart`
- `lib/core/di/app_providers.dart`
- `test/model_storage_service_test.dart`
- `test/catalog_and_engine_test.dart` *(garantir compatibilidade de construtores/testes existentes)*

#### O que fazer
1. **Conectar `ModelStorageService` em `ModelManager` (`lib/domain/model_manager.dart`):**
   - Adicionar `final ModelStorageService storageService;` no `ModelManager` (com default `ModelStorageService()` quando omitido em testes).
   - Atualizar `_getModelsDir()`:
     - Se `modelsDirectoryResolver != null`, manter comportamento atual (usado por testes unitários isolados).
     - Caso contrário, retornar `await storageService.resolveWritableModelsDirectory()`.
   - Atualizar `cancelAndDeleteModel(String modelId, String fileName)`:
     - Tentar remover o arquivo tanto do caminho registrado no `db.getInstalledModel(modelId)` quanto do diretório atual (`_getModelsDir()`), além de limpar `.part`, removendo depois o registro no banco.
2. **Implementar `Future<int> migrateLegacyModelsIfNeeded()` no `ModelManager`:**
   - Se `!(await storageService.hasStoragePermission())`, retornar `0` silenciosamente (sem erro).
   - Verificar se `legacyDir = await storageService.getLegacyPrivateModelsDirectory()` existe.
   - Listar arquivos `.gguf` em `legacyDir`:
     - Para cada arquivo `sourceFile`:
       - Destino: `targetFile = File(p.join(publicDir.path, p.basename(sourceFile.path)))`.
       - Se `targetFile` ainda não existe (ou tem tamanho diferente):
         - Tentar `sourceFile.rename(targetFile.path)`; se lançar `FileSystemException` (partições diferentes no Android), copiar para `targetFile.path + '.part'`, validar `length()`, renomear para `targetFile.path` e deletar `sourceFile`.
       - Atualizar qualquer registro em `db.listInstalledModels()` cujo `path == sourceFile.path` (ou `p.basename(rec.path) == p.basename(sourceFile.path)`) para apontar para `targetFile.path`.
   - Retornar a quantidade de modelos migrados.
3. **Implementar `Future<int> syncExistingModelsFromDisk(ModelCatalog catalog)` no `ModelManager`:**
   - Se `!(await storageService.hasStoragePermission())`, retornar `0`.
   - Obter `publicDir = await storageService.getPublicModelsDirectory(ensureExists: true)`.
   - Para cada `model` em `catalog.models`:
     - Verificar `file = File(p.join(publicDir.path, model.file))`.
     - Se `await file.exists()` e `await file.length() > 0`:
       - Verificar registro atual no banco (`await db.getInstalledModel(model.id)`).
       - Se não existir ou estiver com `path != file.path` ou `status != InstalledModelStatus.ready`:
         - Validar tamanho (se `model.sizeBytes > 0`, aceitar se `actualSize == model.sizeBytes`, ou registrar quando `model.sizeBytes == 0`).
         - Chamar `db.upsertInstalledModel(...)` com `path: file.path`, `status: InstalledModelStatus.ready`, `sizeBytes: actualSize`, `downloadedBytes: actualSize`.
         - Incrementar contador de modelos reconectados.
   - Se nenhum modelo ativo válido estiver configurado e ao menos 1 modelo foi descoberto, definir `active_model_id` para o primeiro encontrado.
4. **Atualizar `lib/core/di/app_providers.dart`:**
   - Injetar `storageService: ref.watch(modelStorageServiceProvider)` em `modelManagerProvider`.
5. **Testes (`test/model_storage_service_test.dart`):**
   - Testar `migrateLegacyModelsIfNeeded()`: cria `.gguf` na pasta legada + registro no `AppDatabase` → executa migração → confirma arquivo movido para pasta pública, origem removida e `path` atualizado no SQLite.
   - Testar `syncExistingModelsFromDisk(catalog)`: coloca um arquivo `.gguf` com nome e tamanho compatíveis diretamente na pasta pública (simulando cópia pelo Gerenciador de Arquivos ou reinstalação do APK) com banco vazio → executa sync → confirma registro criado no `AppDatabase` como `InstalledModelStatus.ready`.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/domain/model_manager.dart lib/core/di/app_providers.dart test/model_storage_service_test.dart test/catalog_and_engine_test.dart
  git commit -m "feat(models): store models in Lori/models with legacy migration and disk discovery"
  ```

---

### Etapa 3 — UX na `ModelsScreen` e `HomeScreen` (Diálogo de Permissão, Caminho Visível e Re-escanear Pasta)

#### Objetivo
Garantir uma experiência clara e transparente para o usuário: explicar a permissão antes de solicitá-la, exibir onde os modelos ficam armazenados (`Armazenamento interno/Lori/models`) e permitir re-escanear a pasta após copiar arquivos manualmente.

#### Arquivos a alterar
- `lib/features/models/models_screen.dart`
- `lib/features/home/home_screen.dart`
- `test/widget_test.dart`

#### O que fazer
1. **`lib/features/models/models_screen.dart`:**
   - Em `_loadData()`:
     - Se `await storageService.hasStoragePermission()` for `true`, executar `await modelManager.migrateLegacyModelsIfNeeded()` e `await modelManager.syncExistingModelsFromDisk(catalog)` antes de listar `installed_models`.
   - Adicionar um card informativo compacto no topo da lista de modelos (estilizado com `LoriCard`, `LoriTokens` e `LoriTypography`):
     - Ícone `Icons.folder_open_rounded` + título `"PASTA DOS MODELOS"`.
     - Texto exibindo `ModelStorageService.displayPathPt` (`Armazenamento interno/Lori/models`).
     - Subtítulo explicando que os arquivos `.gguf` ficam acessíveis pelo Gerenciador de Arquivos (fora da pasta Downloads) e podem ser copiados manualmente para lá.
     - Botão compacto **"Verificar pasta"** (`Icons.refresh_rounded`) que solicita permissão (se necessário) e chama `syncExistingModelsFromDisk(catalog)` + `_loadData()`, exibindo `SnackBar` com o resultado (*"X modelo(s) encontrado(s) em Lori/models."* ou *"Nenhum novo modelo encontrado."*).
   - Antes de iniciar `_downloadModel(CatalogModel model)`:
     - Verificar `await storageService.hasStoragePermission()`.
     - Se `false`, abrir um `AlertDialog` claro em PT-BR explicando:
       - Título: `"Acesso à pasta Lori/models"`
       - Corpo: `"Para salvar os modelos em uma pasta visível no Gerenciador de Arquivos (Armazenamento interno/Lori/models), a Lori precisa da permissão de acesso aos arquivos do aparelho."`
       - Ações: `"Cancelar"` e `"Permitir"`.
     - Ao tocar em `"Permitir"`, chamar `storageService.requestStoragePermission()`.
     - Se `permanentlyDenied`, mostrar `SnackBar` com botão `"Configurações"` chamando `openAppSettings()` (do `permission_handler`).
     - Só prosseguir com `modelManager.downloadModel(...)` se a permissão for concedida.
2. **`lib/features/home/home_screen.dart`:**
   - Em `_refreshActiveModelInfo()`:
     - Se `await ref.read(modelStorageServiceProvider).hasStoragePermission()` for `true`, executar `await ref.read(modelManagerProvider).migrateLegacyModelsIfNeeded()` e `await ref.read(modelManagerProvider).syncExistingModelsFromDisk(catalog)` antes de consultar o modelo ativo no banco, garantindo que a Home já mostre `"Instalado"` imediatamente após migração ou reinstalação.
3. **Testes (`test/widget_test.dart`):**
   - Adicionar widget test verificando que `ModelsScreen` exibe o caminho `Armazenamento interno/Lori/models` e o botão `Verificar pasta`.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/features/models/models_screen.dart lib/features/home/home_screen.dart test/widget_test.dart
  git commit -m "feat(models-ui): add storage permission prompt, visible Lori/models path and folder rescan"
  ```

---

### Etapa 4 — Documentação Arquitetural e Validação Final

#### Objetivo
Documentar a nova política de armazenamento dos modelos e validar toda a base de código.

#### Arquivos a alterar
- `docs/DECISIONS.md`
- `docs/PROGRESS.md`

#### O que fazer
1. Atualizar `docs/DECISIONS.md` registrando:
   - Mudança da pasta de modelos `.gguf` para `/storage/emulated/0/Lori/models/` (`Armazenamento interno/Lori/models`), fora da pasta `Download/`, mantendo `lori_db.sqlite` privado em `app_flutter`.
   - Uso de `MANAGE_EXTERNAL_STORAGE` (API 30+) e `READ/WRITE_EXTERNAL_STORAGE` (API 26–29) por necessidade de acesso POSIX real exigido pelo `llama.cpp` (`llamadart`), com observação sobre distribuição direta (APK) vs. política da Google Play Store.
   - Uso de `.nomedia`, migração cross-device segura da pasta legada e descoberta automática de `.gguf` copiados manualmente.
2. Atualizar `docs/PROGRESS.md` com a nova seção concluída.
3. Validar:
   - `dart analyze` → **0 erros e 0 avisos**
   - `flutter test` → **todos os testes verdes**

#### Commit final
```bash
git add docs/DECISIONS.md docs/PROGRESS.md
git commit -m "docs: record public Lori/models storage architecture and migration strategy"
```

---

## 4. Checklist de Verificação no Aparelho (Pós-Implementação)

- [ ] Ao tocar em **Baixar** na tela **Modelos**, o diálogo explica a necessidade da permissão e abre a tela de permissão do Android.
- [ ] Após conceder a permissão e baixar um modelo, o arquivo `.gguf` aparece no **Gerenciador de Arquivos** em **`Armazenamento interno > Lori > models`** (e **não** em `Download/`).
- [ ] Modelos já baixados anteriormente na pasta privada são migrados automaticamente para `Lori/models` sem precisar baixar novamente.
- [ ] Se o app for desinstalado e reinstalado mantendo o `.gguf` em `Lori/models`, ao conceder permissão e abrir **Modelos** (ou tocar em **Verificar pasta**), o modelo é reconhecido automaticamente como **Instalado** e carrega normalmente no chat.
