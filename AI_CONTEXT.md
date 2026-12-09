# AI_CONTEXT.md

Documento de contexto para IAs que forem trabalhar neste projeto. Leia primeiro a seção "Qual arquivo pedir para cada tarefa" e depois apenas os arquivos indicados.

## Visão geral

App Android em Flutter (Dart 3, Material 3) que funciona como gerenciador de arquivos do armazenamento interno (`/storage/emulated/0`). Tem navegador de arquivos (com renomear individual e em lote), visualizador somente leitura (imagem, vídeo, PDF, texto/JSON), análise de espaço, limpeza por regras com prévia e confirmação, e lixeira própria com restauração.

- Só existe a pasta `lib/` e o `pubspec.yaml` no repositório. A pasta `android/` é gerada pelo `flutter create` e não faz parte do código.
- Não há gerenciador de estado externo. Estado de tela fica em `StatefulWidget`; estado global é feito com dois singletons descritos abaixo.
- Todo texto de interface está em português do Brasil.
- Sem testes automatizados.

## Convenções do projeto

- Mudanças pequenas e pontuais; não reescrever arquivos inteiros sem necessidade.
- Seguir o estilo existente: `StatefulWidget` simples, serviços com métodos `static` (`StorageService`) ou singleton `ChangeNotifier` (`rulesService`).
- Caminhos usam o pacote `path` importado como `p`. A raiz é sempre a constante `kRoot`.
- Operações de arquivo são `async` com `dart:io`; falhas por permissão ou arquivo removido são engolidas com `catch` e contadas como falha, nunca derrubam a tela.
- O visualizador é **somente leitura**: nenhuma página pode ter campo editável nem gravar no arquivo aberto. A única ação de arquivo ali é "Renomear", que não altera o conteúdo.
- Lógica que monta nomes (renomear em lote) fica em código puro (`utils/rename_logic.dart`), sem `BuildContext` e sem disco.

## Mecanismos globais (importante ao alterar qualquer tela)

1. **`fsChanged`** (`ValueNotifier<int>` em `storage_service.dart`): sobe a cada mudança feita pelo app no sistema de arquivos (apagar, mover para lixeira, restaurar, purgar, **renomear**). `BrowserScreen` e `TrashScreen` escutam e recarregam. Quem criar uma nova operação que altere arquivos deve chamar `notifyFsChanged()`.
2. **`rulesService`** (singleton de `RulesService`, em `rules_service.dart`): guarda as regras e a opção `useTrash`, persistidas em `SharedPreferences` (chaves `rules_v1` e `use_trash`). É carregado em `PermissionGate._check()` depois que a permissão é concedida. Telas reativas usam `ListenableBuilder(listenable: rulesService, ...)`.
3. **Lixeira própria**: pasta `/storage/emulated/0/.LixeiraApp` com um `index.json` (id da entrada → caminho original, data, tamanho, se é pasta) e um `.nomedia`. Itens são movidos por rename (com cópia + delete como fallback para arquivos). Entradas com mais de 7 dias são apagadas por `purgeTrash()` na abertura do app. **Itens da lixeira não podem ser renomeados** (o `index.json` depende dos nomes); `StorageService.isInTrash` barra isso no serviço.
4. **Varredura**: `StorageService.walk()` percorre pastas de forma iterativa, devolve só arquivos e ignora `Android/data`, `Android/obb` e a lixeira. Erros de permissão em uma pasta são ignorados.
5. **Renomear nunca sobrescreve**: o `rename` do Dart sobrescreve o destino se ele existir, então todo código de renomear confere `_exists` antes. Trocas de nomes dentro do lote usam nomes temporários `.rn_<timestamp>_<n>` na própria pasta.

## Estrutura de pastas

```
pubspec.yaml
README.md                         # documentação pública para o GitHub
AI_CONTEXT.md                     # este arquivo
lib/
├── main.dart
├── models/
│   ├── file_item.dart
│   └── cleanup_rule.dart
├── services/
│   ├── storage_service.dart
│   ├── rules_service.dart
│   └── file_actions.dart
├── screens/
│   ├── permission_gate.dart
│   ├── home_screen.dart
│   ├── browser_screen.dart
│   ├── viewer_screen.dart
│   ├── rename_dialog.dart          # novo
│   ├── batch_rename_screen.dart    # novo
│   ├── storage_screen.dart
│   ├── cleanup_screen.dart
│   ├── cleanup_preview_screen.dart
│   ├── rule_editor_screen.dart
│   └── trash_screen.dart
└── utils/
    ├── format.dart
    ├── paths.dart
    └── rename_logic.dart           # novo
```

Dependências entre camadas: `screens` usa `services`, `models` e `utils`; `services` usa `models` e `utils`; `models` usa `utils`; `utils` não depende de nada do projeto (`rename_logic.dart` só importa `dart:convert`).

## Qual arquivo pedir para cada tarefa

| Tarefa | Arquivos |
|---|---|
| Mudar o visual do navegador, adicionar ação (copiar, compartilhar, mover) | `screens/browser_screen.dart`, `services/storage_service.dart` |
| Renomear um item (diálogo, validação de nome) | `screens/rename_dialog.dart`, `utils/rename_logic.dart` (`validateNewName`), `services/storage_service.dart` (`renameItem`) |
| Renomear em lote (opções, prévia, conflitos, desfazer) | `screens/batch_rename_screen.dart`, `utils/rename_logic.dart`, `services/storage_service.dart` (`renameBatch`, `undoRename`), `screens/browser_screen.dart` (abre a tela e mostra o SnackBar "Desfazer") |
| Nova opção de nome no lote (ex.: remover acentos) | `utils/rename_logic.dart` (`RenameOptions`, `_newName`), `screens/batch_rename_screen.dart` |
| Melhorar leitura/visualização (novo tipo de arquivo, Markdown, EPUB) | `screens/viewer_screen.dart`, `models/file_item.dart` |
| Busca, quebra de linha ou limites do visualizador de texto | `screens/viewer_screen.dart` (`_TextPage`, constantes `_maxBytes`, `_maxRows`, `_maxRowChars`) |
| Adicionar uma extensão a uma categoria ou ao visualizador | `models/file_item.dart` |
| Nova condição em regra de limpeza (ex.: por data de criação, pasta vazia) | `models/cleanup_rule.dart`, `screens/rule_editor_screen.dart`, `services/rules_service.dart` (só se afetar a varredura) |
| Mudar regras padrão | `services/rules_service.dart` (método `_defaults`) |
| Automação em segundo plano (workmanager, notificação) | `services/rules_service.dart`, `services/storage_service.dart`, `pubspec.yaml`, manifest Android |
| Mudar comportamento da lixeira (prazo, restauração) | `services/storage_service.dart`, `screens/trash_screen.dart` |
| Detector de duplicados | `services/storage_service.dart` (varredura), nova tela em `screens/`, `screens/home_screen.dart` (nova aba) |
| Mudar tela de Espaço (gráficos, categorias) | `screens/storage_screen.dart`, `models/file_item.dart` |
| Adicionar aba ou mudar a navegação | `screens/home_screen.dart` |
| Problema de permissão ao abrir o app | `screens/permission_gate.dart` |
| Tema, cores, título | `main.dart` |
| Formato de tamanho ou data | `utils/format.dart` |
| Mudar a raiz do armazenamento (cartão SD) | `utils/paths.dart` e todo uso de `kRoot` (`grep kRoot lib`) |
| Mensagem/diálogo de confirmação de exclusão | `services/file_actions.dart` |

## Contexto de cada arquivo

### `pubspec.yaml`
Dependências: `permission_handler`, `shared_preferences`, `open_filex`, `path`, `pdfx`, `video_player`. SDK Dart `>=3.3.0 <4.0.0`. Peça este arquivo ao adicionar pacotes. As funções de renomear e as melhorias do visualizador não adicionaram pacotes.

### `lib/main.dart`
Ponto de entrada. Classe `App` (`MaterialApp`) com tema claro e escuro Material 3 (`colorSchemeSeed: Colors.indigo`, `ThemeMode.system`). A tela inicial é `PermissionGate`.

### `lib/utils/paths.dart`
- `kRoot`: constante `'/storage/emulated/0'`, usada em todo o app.
- `prettyPath(path)`: devolve "Armazenamento interno" para a raiz ou o caminho relativo à raiz, para exibição.

### `lib/utils/format.dart`
- `formatBytes(int)`: "1.5 MB", "230 KB" etc.
- `formatDate(DateTime)`: `dd/MM/yyyy HH:mm`, sem depender de `intl`.

### `lib/utils/rename_logic.dart`
Código puro (sem disco, sem `BuildContext`), fácil de testar.
- `RenameInput(name, isDir, modified)`: dados mínimos de um item.
- `RenameOptions`: prefixo, sufixo, localizar/substituir (+ `ignoreCase`), numeração (`numberText`, `numberStart`, `numberDigits`), `caseMode`, data (`insertDate`, `dateFormat`, `dateAtEnd`) e `keepExtension` (padrão `true`). Ordem de aplicação: substituir → numeração → prefixo/sufixo → data → caixa. A numeração substitui o nome base e segue a ordem da lista recebida.
- `enum CaseMode { none, upper, lower, capitalize }` (`capitalize` = só a primeira letra do nome em maiúscula) e `enum RenameIssue { none, invalid, duplicate, exists }`.
- `buildRenamePreview(items, options, folderNames)` → `List<RenamePreview>` (`oldName`, `newName`, `issue`, `changed`, `hasIssue`). Conflitos só em itens que mudam de nome: nome inválido/vazio, repetido no lote, ou já existente na pasta (item de fora do lote). Comparação sem diferenciar maiúsculas.
- `validateNewName(name, currentName:, siblingsLower:)`: valida o nome do renomear individual (vazio, `/`, nulo, `.`/`..`, mais de 255 bytes, igual ao atual, já existe).
- `splitName`, `baseNameLength`, `formatDatePattern` (tokens `yyyy MM dd HH mm ss`).
- Só o último ponto conta como extensão (`a.tar.gz` → `.gz`); pastas e nomes que começam com ponto não têm extensão.

### `lib/models/file_item.dart`
- `enum FileCategory`: image, video, audio, document, apk, archive, other.
- `extension FileCategoryUi`: `label`, `icon` e `color` por categoria (usado em lista, grade e tela de Espaço).
- Conjuntos de extensões (`_imageExts`, `_videoExts`, `_audioExts`, `_docExts`, `_apkExts`, `_archiveExts`, `_textExts`): definem categoria e o que o visualizador aceita. Para suportar uma extensão nova, edite aqui.
- `class FileItem`: `path`, `isDir`, `size`, `modified`; getters `name`, `ext`, `category`, `isTextLike`, `isViewable` (imagem, vídeo, PDF ou texto); `static Future<FileItem?> fromEntity(FileSystemEntity)` que faz `stat` e devolve null em erro.

### `lib/models/cleanup_rule.dart`
- `class CleanupRule` (imutável): `id`, `name`, `folder`, `enabled`, `extensions`, `olderThanDays`, `largerThanMb`, `nameContains`, `recursive`.
- `hasCondition`: pelo menos uma condição preenchida.
- `matches(FileItem, DateTime now)`: AND de todas as condições preenchidas; nunca casa pastas nem regras sem condição.
- `summary`: texto exibido na lista de regras.
- `copyWith({enabled})`: só permite trocar `enabled`. Se precisar copiar outros campos, estenda este método.
- `toJson` / `fromJson`: formato salvo em `SharedPreferences`. Ao adicionar um campo, trate `null` no `fromJson` para não quebrar regras já salvas.

### `lib/services/storage_service.dart`
- Globais: `fsChanged`, `notifyFsChanged()`.
- `OpResult(ok, failed, bytes)`: resultado de operações em lote.
- `RenamePair(from, to, isDir)`: um item a renomear (caminhos completos). Também alimenta o desfazer.
- `TrashEntry`: `id`, `originalPath`, `deletedAt`, `size`, `isDir`, `name`, `daysLeft`, `toFileItem()`.
- `StorageService` (tudo `static`):
  - `trashRetentionDays` (7), `trashPath`.
  - `listDir(path)`: lista uma pasta (lança exceção se não puder abrir). `listNames(dir)`: só os nomes, sem `stat`.
  - `walk(start, {recursive})`: `Stream<FileItem>` de arquivos.
  - `moveToTrash(List<FileItem>)`, `deleteForever(List<FileItem>)`: operações em lote que chamam `notifyFsChanged()`.
  - `listTrash()`, `restore(entry)` (cria sufixo " (restaurado)" se o destino já existir), `purgeTrash()`, `emptyTrash()`, `deleteTrashEntry(entry)`.
  - Renomear: `isInTrash(path)`; `renameItem(FileItem, newName)` devolve `null` se deu certo ou a mensagem de erro; `renameBatch(List<RenamePair>, {List<RenamePair>? done})` devolve `OpResult` e preenche `done` com os pares aplicados; `undoRename(done)` restaura os nomes anteriores. Os três recusam itens da lixeira, nunca sobrescrevem e chamam `notifyFsChanged()`. Mudança só de maiúsculas/minúsculas e trocas de nomes passam por nome temporário.
  - Internos: `_readIndex`, `_writeIndex`, `_move`, `_purge`, `_rename`, `_exists`.

### `lib/services/rules_service.dart`
- `RuleResult(rule, files)` com getter `bytes`: resultado da prévia por regra.
- `RulesService extends ChangeNotifier`: `rules`, `useTrash`, `load()`, `setUseTrash`, `upsert`, `remove`, `setEnabled`, `preview(List<CleanupRule>)`.
- `preview` só procura, não apaga. Um arquivo que casa com várias regras aparece só na primeira.
- `_defaults()`: quatro regras iniciais (temporários e logs, APKs velhos, Downloads antigos, capturas antigas).
- Singleton `rulesService` no final do arquivo.

### `lib/services/file_actions.dart`
- `performDelete(items)`: escolhe `moveToTrash` ou `deleteForever` conforme `rulesService.useTrash`.
- `confirmAndDelete(context, items)`: mostra o diálogo de confirmação, executa e mostra um `SnackBar` com o resultado. Devolve `true` se a operação foi executada. É o único caminho de exclusão usado pelas telas; mantenha assim para a confirmação nunca ser pulada.

### `lib/screens/permission_gate.dart`
Verifica `Permission.manageExternalStorage`. Se concedida, carrega `rulesService`, dispara `purgeTrash()` e mostra `HomeScreen`. Se não, mostra explicação e botão que abre as configurações do Android; reverifica ao voltar para o app (`WidgetsBindingObserver`).

### `lib/screens/home_screen.dart`
`NavigationBar` com quatro abas dentro de um `IndexedStack`: `BrowserScreen`, `StorageScreen`, `CleanupScreen`, `TrashScreen`. As quatro telas ficam vivas ao mesmo tempo, então nenhuma deve fazer trabalho pesado no `initState`.

### `lib/screens/browser_screen.dart`
Aba Arquivos. Estado: pasta atual, itens, ordenação, modo grade, ocultos, busca, seleção.
- Navegação por pastas com trilha clicável e atalhos na raiz; `PopScope` trata o botão voltar (limpa seleção, fecha busca, sobe um nível).
- `_visible`: aplica filtro de ocultos, busca e ordenação (pastas sempre primeiro).
- `_openFile`: abre o `ViewerScreen` com todos os arquivos visualizáveis da pasta, ou `OpenFilex.open` para os demais.
- Seleção por toque longo; exclusão via `confirmAndDelete`.
- Renomear (botão na barra de seleção, `_renameSelected`): 1 item abre `showRenameDialog`; 2 ou mais abrem `BatchRenameScreen` na ordem da lista (`_selectedInListOrder`). Ao voltar do lote, mostra SnackBar com o resultado e a ação "Desfazer" (15 s, chama `StorageService.undoRename`). Seleção que inclui item da lixeira (com "Mostrar ocultos") é recusada.
- Recarrega quando `fsChanged` muda.
- Também exporta `enum SortBy`.

### `lib/screens/rename_dialog.dart`
`showRenameDialog(context, FileItem)` → `Future<String?>` (novo caminho completo, ou `null` se cancelou). Campo com o nome atual, selecionando só o nome base (extensão preservada). Valida ao digitar com `validateNewName` usando os nomes da pasta (`listNames`); o botão só habilita com nome válido. Funciona para arquivos e pastas. Usado pelo navegador e pelo visualizador.

### `lib/screens/batch_rename_screen.dart`
`BatchRenameScreen(items)` (itens na ordem da lista, mesma pasta) e `BatchRenameOutcome(result, done)`, devolvido no `Navigator.pop`. Opções em seções expansíveis (prefixo/sufixo, substituir, numeração, caixa, data, manter extensão); a prévia "nome atual → novo nome" é recalculada a cada mudança com `buildRenamePreview`. Itens em conflito ficam destacados em vermelho e o botão Renomear fica **bloqueado** enquanto houver conflito, a pasta estiver sendo lida ou a leitura da pasta falhar. Aplica com `StorageService.renameBatch`.

### `lib/screens/viewer_screen.dart`
`ViewerScreen(files, index)`: `PageView` entre arquivos. **Somente leitura.** AppBar com "Tela cheia" (só imagem/vídeo), "Renomear", "Abrir em outro app" e "Detalhes". Mantém uma cópia local da lista (o caminho muda ao renomear). Escolhe a página por tipo em `_pageFor`:
- Arquivo que sumiu → `_MessagePage` ("Arquivo não encontrado").
- `_ImagePage`: `InteractiveViewer` com `Image.file`; toque alterna a tela cheia; formato que não decodifica mostra `_MessagePage`.
- `_VideoPage`: `VideoPlayerController.file`, play/pause e barra de progresso; toque na imagem alterna a tela cheia.
- `_PdfPage`: `pdfx` (`PdfControllerPinch` e `PdfViewPinch`, com `builders` para carregando/erro).
- `_TextPage`: lê até 2 MB (`_maxBytes`) com `RandomAccessFile`; decodifica, formata JSON e separa em linhas **em outro isolate** (`compute(_parseText, ...)`), com limite de 100 mil linhas e linhas de mais de 2000 caracteres partidas em várias (sem número nas continuações). Barra com slider de fonte, botão de quebra de linha (ligada por padrão; desligada usa rolagem horizontal e altura fixa por linha) e busca (sem diferenciar maiúsculas, destaque das ocorrências, anterior/próxima, contador, limite de 5000). Cores vêm do `ColorScheme`, então valem para claro e escuro. Com quebra de linha ligada, a rolagem até a ocorrência é aproximada em arquivos muito grandes.
- Tipo sem suporte interno → `_MessagePage` (nome, tamanho e "Abrir em outro app"). `_MessagePage` também é usada nos erros de leitura. `_openExternal` avisa quando não há app para abrir.
- Tela cheia: `SystemUiMode.immersiveSticky`, esconde a AppBar, mostra um botão de sair no canto; sai sozinha ao deslizar para um arquivo que não é imagem/vídeo e ao fechar a tela.
Para suportar um tipo novo, crie uma página `_XPage`, ligue-a em `_pageFor` e inclua a extensão em `isViewable` (`file_item.dart`).

### `lib/screens/storage_screen.dart`
Aba Espaço. Botão "Analisar" percorre tudo com `walk`, soma bytes por `FileCategory` e mantém os 100 maiores durante a varredura, exibindo os 50 maiores no fim. Seleção com checkbox e exclusão via `confirmAndDelete`. Não varre automaticamente ao abrir.

### `lib/screens/cleanup_screen.dart`
Aba Limpeza. Interruptor "Usar lixeira", botão para analisar as regras ativas, lista de regras com liga/desliga, edição ao toque e menu (analisar só esta, excluir). Chama `rulesService.preview` e abre `CleanupPreviewScreen`. FAB abre `RuleEditorScreen` para nova regra.

### `lib/screens/cleanup_preview_screen.dart`
Recebe `List<RuleResult>`. Lista agrupada por regra, tudo marcado por padrão, com marcar/desmarcar por grupo. Botão inferior apaga o selecionado via `confirmAndDelete` e fecha a tela em caso de sucesso.

### `lib/screens/rule_editor_screen.dart`
Formulário de criar/editar regra: nome, pasta (campo + chips de atalho), subpastas, extensões, dias, MB, nome contém. Validações: nome obrigatório, pasta dentro de `kRoot`, ao menos uma condição. Salva com `rulesService.upsert`. Novos campos de regra precisam ser adicionados aqui e em `cleanup_rule.dart`.

### `lib/screens/trash_screen.dart`
Aba Lixeira. Lista `StorageService.listTrash()` com dias restantes, restaurar, apagar de vez e esvaziar. Recarrega quando `fsChanged` muda.

## Armadilhas conhecidas

- `copyWith` de `CleanupRule` só altera `enabled`.
- `FileItem.size` de uma pasta é o tamanho da entrada de diretório, não o conteúdo; a lixeira registra esse valor para pastas.
- A listagem e a varredura chamam `stat` por entrada; pastas muito grandes podem demorar.
- `withValues(alpha:)`, `PopScope.onPopInvokedWithResult` e `surfaceContainerHighest` exigem Flutter recente (3.27 ou mais novo).
- O código nunca foi compilado no ambiente em que foi gerado; se houver erro de build ou de versão de pacote, comece por `pubspec.yaml`. Pontos mais sensíveis a versão: `PdfViewPinchBuilders`/`DefaultBuilderOptions` (`pdfx`), `ResultType` (`open_filex`) e `compute` (Flutter).
- Operações de exclusão fora de `file_actions.dart` ignoram a confirmação e a opção de lixeira; evite.
- `File.rename`/`Directory.rename` do Dart sobrescrevem o destino se ele existir. Qualquer novo código de renomear/mover deve conferir `_exists` antes (veja `renameItem` e `renameBatch`).
- Se o app for fechado no meio de uma troca de nomes do lote, podem sobrar itens com nome `.rn_<número>` (ocultos) na pasta. É raro, e o item continua intacto.
- O armazenamento do Android costuma ser case-insensitive; por isso os conflitos do lote comparam nomes em minúsculas e a mudança só de maiúsculas passa por nome temporário.
- O "Desfazer" do lote vive no SnackBar do navegador (15 s); depois que ele some, não há como desfazer pelo app.
- O diálogo de renomear e a tela de lote só validam `/` e caractere nulo. Outros caracteres que o Android recusar (se houver) aparecem como falha na operação, não como erro de validação.
