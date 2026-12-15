# Chatwoot Custom — fork de fazer-ai/chatwoot

@../AGENTS.md

As diretrizes de desenvolvimento do projeto estão no `AGENTS.md` importado acima (é do upstream; não editar).
Este arquivo é o contexto **deste** fork. Detalhes de infraestrutura e do cliente ficam no `CLAUDE.local.md`
(fora do git, porque este repositório é público).

Responder em pt-BR. Código, comentários e mensagens de commit seguem o padrão do repositório (inglês).

## REGRA PRINCIPAL — branches, merges e releases

Cadeia: `chatwoot/chatwoot` → `fazer-ai/chatwoot` (**upstream**) → `willianm18/chatwoot` (**origin**). Só se escreve
no origin.

- **`main` do origin é o produto**: código da fazer.ai + as nossas mudanças. É dele que sai a imagem de produção.
  Nunca commitar direto no `main`.
- **Toda mudança nossa** em branch própria a partir do `main` (`feat/…`, `fix/…`, `chore/…`), PR no **origin**
  (`gh pr create --repo willianm18/chatwoot`), merge com **squash**.
- **Sincronizar com a fazer.ai** só por release (tag `vX.Y.Z-fazer-ai.N`), numa branch própria, e merge com
  **merge commit — nunca squash** (o squash corta a ancestralidade e o próximo sync vira conflito em tudo):
  ```bash
  git fetch upstream --tags
  git switch -c chore/sync-upstream-<tag> main
  git merge <tag>            # resolver conflitos, rodar os specs do que é nosso
  # PR para main → gh pr merge <n> --merge
  git rev-list --count main..<tag>   # depois do merge: tem que dar 0
  ```
- **Releases nossas**: tag `<tag da fazer.ai>-custom.<N>` (ex.: `v4.18.0-fazer-ai.132-custom.1`), criada a partir do
  `main`. **Cortar a release é o que dispara o build e publica a imagem** `ghcr.io/willianm18/chatwoot` (workflow
  "Publish custom CE docker image"); nunca `workflow_dispatch push=true`. Antes de cortar, rodar a skill
  `release-user-notes` (notas en/pt-BR/es no corpo). Numerar pela tag (`git ls-remote --tags`), nunca por
  `gh release list`; depois conferir que a tag aponta pro commit certo (`git rev-parse <tag>^{commit}`).
- **Dois ambientes, imagem nova SEMPRE em homologação antes de produção.** Há um ambiente de HML e um de PRD
  (domínios/containers no `CLAUDE.local.md`, fora do git). Toda imagem nova sobe primeiro em HML pra teste; só
  depois em PRD. Rollback = reapontar o deploy pra a tag de release anterior (as tags antigas ficam no ghcr; nunca
  apagar).
- **Fluxo completo de entrega:** melhoria em branch `feat/|fix/` → PR no origin → **merge squash** → (quando
  precisar) **sync do fazer.ai** por tag em branch própria, **merge commit (nunca squash)** → **cortar release**
  `…-custom.N` → imagem → **HML** → **PRD**.
- **Nunca** abrir PR, issue ou push na fazer.ai nem no chatwoot sem o usuário pedir. Nunca fazer push nem abrir PR
  no origin sem o usuário pedir.
- Para manter os conflitos raros: código novo em arquivos novos (prefixo `custom`), traduções em arquivos próprios,
  edição em arquivo do upstream só se não houver outro jeito — e registrada em "Mudanças nossas" abaixo.

## O que é

- `willianm18/chatwoot` = fork de [`fazer-ai/chatwoot`](https://github.com/fazer-ai/chatwoot), que por sua vez é fork
  do [`chatwoot/chatwoot`](https://github.com/chatwoot/chatwoot). A fazer.ai acompanha as releases oficiais e soma
  recursos de WhatsApp (conector nativo em Go, grupos, reações, edição, histórico, ligações), chat interno,
  mensagens agendadas etc.
- Objetivo deste fork: o que falta para um atendimento "nativo" de WhatsApp, mantendo o merge do upstream barato.

## Remotes e sincronização

O `AGENTS.md` foi escrito para o repositório da fazer.ai: lá `origin` é `fazer-ai/chatwoot` e `upstream` é
`chatwoot/chatwoot`. **Aqui não**, e as seções "Git Remotes & PRs", "Cutting a release", "Pro repo gotchas" e o
fluxo da skill `sync-fork` não se aplicam como estão.

- `origin` = `willianm18/chatwoot`; `upstream` = `fazer-ai/chatwoot` (branch `main`, tags `vX.Y.Z-fazer-ai.N`).
- `gh repo set-default willianm18/chatwoot` já está feito neste clone. Sem isso o `gh pr create` abre PR no
  repositório pai (fazer-ai). **Nunca abrir PR na fazer.ai nem no chatwoot** sem o usuário pedir.
- Clone parcial (`--filter=blob:none`): blobs antigos baixam sob demanda.
- Sincronização: ver a REGRA PRINCIPAL no topo.
- A skill `.claude/skills/sync-fork` é da fazer.ai (fluxos chatwoot→fazer-ai e CE→Pro). Serve de referência para
  padrões de conflito, mas **não** é o nosso fluxo: o nosso upstream é só `fazer-ai/chatwoot` `main`.

## Regras para manter o merge barato

- Preferir **arquivos novos** a editar arquivos do upstream. Quando precisar editar, mudança mínima e localizada.
  Ver também a REGRA PRINCIPAL no topo.
- Marcar o que é nosso: prefixo/namespace `custom` (ex.: `app/services/custom/…`, `lib/tasks/custom/…`).
- Traduções: seguir "Fork translations" do `AGENTS.md` (nunca editar locale do upstream; en, pt_BR e es sempre).
  Nossas chaves vão em arquivos **nossos** dentro do overlay, ex.:
  `app/javascript/dashboard/i18n/fazer-ai/locale/<locale>/custom.json` e `config/locales/custom.<locale>.yml`,
  para não conflitar com os arquivos da fazer.ai.
- Cada recurso nosso com spec. Migrations novas idempotentes.
- Registrar abaixo, em "Mudanças nossas", todo arquivo do upstream que tivermos editado.

## Licença (importante)

- Fora de `enterprise/`: MIT (Chatwoot Inc. + FAZER.AI LTDA). Manter os avisos de copyright.
- `enterprise/` é licença Chatwoot Enterprise: uso em produção só com assinatura; código derivado pertence à
  Chatwoot Inc. **Nunca copiar nem adaptar código de `enterprise/`** para fora dela. Recurso nosso que dependa do
  que está lá (ex.: ligações de voz) precisa ser escrito do zero.
- Código Pro da fazer.ai (Kanban, chat interno completo) não está aqui e não deve ser reproduzido.

## Backlog (prioridade)

1. **Migration `20250213190934_add_name_to_webhooks` idempotente** (`unless column_exists?(:webhooks, :name)`).
   Ela quebra em banco vindo do Chatwoot oficial, que já criou a coluna em `20251010143218`. Hoje contornamos
   inserindo a versão em `schema_migrations`. Vale abrir issue/PR na fazer.ai também.
2. **Saneamento do histórico importado** (rake task em `lib/tasks/custom/`): ao parear um número que já tinha
   conversas vindas de outro conector (WAHA, via caixa API movida para a nativa), o "Importar conversas antigas"
   duplica mensagens. Regra: casar importada (`content_attributes.imported`) com a já existente pelo mesmo contato
   + direção + horário (±60 s) + texto (ou ambas mídia); na existente, gravar o `source_id` da importada (ganha o ID
   do WhatsApp → reação/resposta citada passam a funcionar nela) e apagar a importada. Importadas sem par ficam,
   mas movidas para uma conversa resolvida de arquivo do contato, fora do atendimento aberto. Mídia do histórico
   chega sem arquivo (`history_media: true`); quando a existente tem o arquivo, ela vence. Modo simulação obrigatório.
3. **Encaminhar mensagem**: ação na mensagem → escolher contato/conversa → enviar pelo conector com a marca
   "Encaminhada" do WhatsApp (na Cloud API não há a marca; reenviar conteúdo).
4. **Nome do agente obrigatório por caixa**: opção na caixa que prefixa `*Nome:*` no servidor (hoje só existe a
   assinatura pessoal, que o agente pode desligar e que não vale para API/automação).
5. **Seção "Grupos"** fixa na barra lateral (hoje feito com pasta/filtro salvo "Tipo de conversa = Grupo").
6. **Pipeline de imagem**: publicar `ghcr.io/willianm18/chatwoot` (pacote privado) a partir de tag/release.
   O fork herdou 21 workflows do upstream; antes de habilitar Actions, desligar o que não é nosso (stale,
   linear sync, codespace, nightly installer...) e deixar só build/test.
7. (Opcional, grande) Ligações de voz sem `enterprise/`.

## Mudanças nossas em arquivos do upstream

- `theme/colors.js` — cor primária da marca trocada para vinho. (1) bloco `woot` (design system antigo)
  remapeado de `blue*` para `ruby*` (importa `ruby`/`rubyDark` do `@radix-ui/colors`); (2) token `n.brand`
  (design system novo, usado em `components-next` via `bg-n-brand`) de `#2781F6` para `#9F1239`. O visível no
  dashboard atual vem do `n.brand`. Reverter = voltar `woot` para `blue*` e `n.brand` para `#2781F6`.
- ~~Separador de assinatura "Sem linha em branco"~~ — **absorvido pela fazer.ai** (#967). No sync da `.165`
  (2026-12-15) o nosso `fazer-ai/locale/<locale>/custom.json` foi apagado: a chave `NONE` vem do `settings.json`
  deles. Não há mais diferença nossa aqui.
- **Encaminhar mensagem (WhatsApp nativo)** — Fase 1 (uma mensagem pelo menu de contexto). Edições em arquivos
  do upstream, mínimas:
  - `config/routes.rb` — `resources :forwards, only: [:create]` aninhado na conversa (bloco
    `scope module: :conversations`), com `get :contacts, on: :collection` (busca de contatos escopada à caixa).
  - `app/javascript/dashboard/modules/conversations/components/MessageContextMenu.vue` — emite `forward` e um
    `MenuItem` "Encaminhar" quando `enabledOptions['forward']`.
  - `app/javascript/dashboard/components-next/message/Message.vue` — gate `forward` em
    `contextMenuEnabledOptions` (caixa WhatsApp de sessão + mensagem encaminhável) e render do
    `ForwardWhatsappPanel`.
  O resto é nosso (arquivos novos): `app/services/custom/messages/forward_service.rb`,
  `app/controllers/api/v1/accounts/conversations/forwards_controller.rb`,
  `components-next/message/forward/ForwardWhatsappPanel.vue`,
  `components-next/message/forward/forwardContactSearch.js`, action `forwardMessages` + método
  `forwardableContacts` na store/API, i18n no overlay `fazer-ai/locale/<locale>/conversation.json`.
  Design/plano em `docs/superpowers/`.
  Reverter = tirar a rota, o item do menu, o gate/painel e apagar os arquivos novos.
  Ajustes pós-HML (2026-10-31): (1) `ForwardService#resolve_target_conversation!` reusa a conversa
  existente do contato na caixa via `target_contact.conversations.where(inbox:)` em vez de derivar
  `source_id` do telefone (o 9º dígito BR fazia criar conversa duplicada); (2) busca de contatos
  escopada à caixa de origem (`forwards#contacts` + `forwardContactSearch.js`), só contatos com thread
  naquela caixa — some a ambiguidade de homônimos de outras caixas; (3) `ForwardWhatsappPanel` sem
  `close-on-focus-out="false"` → fecha ao clicar fora/`Esc` (antes travava a conversa pelo scroll-lock).
  Fase 2 — seleção múltipla estilo WhatsApp (2026-10-31): "Encaminhar" no menu **entra no modo de
  seleção** (não abre o painel direto); bolhas encaminháveis ganham checkbox; barra de ação no nível da
  conversa com contagem + Encaminhar + Cancelar (`Esc`); o painel sobe para a conversa e recebe
  `messageIds`/`conversationId` por props (deixou de usar `useMessageContext`). Arquivos novos nossos:
  `components-next/message/forward/useForwardSelection.js`, `isForwardableMessage.js`,
  `ForwardSelectionBar.vue`, `ConversationForwardOverlay.vue`. Edições upstream mínimas adicionais:
  `components-next/message/Message.vue` (handler do `forward` → `start`; checkbox na bolha; gate reusa
  `isForwardableMessage`; painel removido daqui) e
  `routes/dashboard/conversation/ConversationView.vue` (render do `ConversationForwardOverlay`). i18n das
  chaves `FORWARD.SELECTION_COUNT/N_MESSAGES/CANCEL` no overlay. Design em
  `docs/superpowers/specs/2026-10-31-forward-message-phase2-design.md`.
  Grupos (2026-12-01): encaminhar passou a aceitar **origem grupo** (gate
  `validate_source_conversation!` removido do `ForwardService`) e **destino grupo** — a busca
  `forwards#contacts` inclui grupos (`reachable = telefone presente OU group_type grupo`, `is_group`
  no JSON), `validate_target_contact!` aceita grupo (sem telefone) e `resolve_target_conversation!`
  reusa a conversa existente do grupo (grupo sem telefone não cai no builder por telefone). No
  `ForwardWhatsappPanel.vue`, `selectContact` libera grupo (`!phoneNumber && !isGroup`) e a linha
  mostra `FORWARD.GROUP_LABEL` quando não há telefone/email. i18n `CONVERSATION.FORWARD.GROUP_LABEL`
  no overlay (en/pt_BR/es). Design/plano em `docs/superpowers/` (`*-whatsapp-groups-send-and-forward*`).
  Reverter = restaurar `validate_source_conversation!` e o filtro só-telefone em `forwards#contacts`/
  `validate_target_contact!`, e tirar o gate de grupo no painel.
  Réplicas de grupo (sync `.165`, 2026-12-15): desde a `.160` da fazer.ai cada caixa com o grupo ligado tem
  a sua conversa (réplica, `Whatsapp::Groups::Replicas`) e o dashboard mostra uma timeline consolidada.
  (1) Destino grupo → `resolve_group_conversation!` usa a **réplica da caixa de origem** e só se
  `Replicas.reply_open?` (número ainda no grupo + grupo ligado); senão 422. (2) Origem na timeline
  consolidada → o controller passa `source_conversations: Consolidation.visible_replicas(...)`, porque a
  mensagem mostrada pode ser linha de outra réplica. (3) `forwards#contacts` só lista grupo com
  `contact_inboxes.group_enabled` e sem `group_left_at` naquela caixa.
- **Enviar mensagem a um grupo pela página do contato** (2026-12-01) — "Enviar mensagem" num contato-grupo
  (`group_type === 'group'`) **não abre o composer** (grupo não vira chamado e tem conversa única); vai
  direto pra conversa existente do grupo. Edição mínima no upstream:
  `app/javascript/dashboard/components-next/NewConversation/ComposeConversation.vue` — `isGroupContact`
  + `goToGroupContactConversation` (busca `contactConversations/get`, acha a conversa `group_type` grupo,
  `router.push`; fallback abre o composer via `popoverRef.show()` se não houver thread) e wrapper
  `<span @click.stop>` no slot do trigger quando grupo. Design em
  `docs/superpowers/specs/2026-12-01-whatsapp-groups-send-and-forward-design.md`.
  Reverter = tirar o `isGroupContact`/`goToGroupContactConversation` e o wrapper `@click.stop`.
- **Cor por caixa** (`custom_color` em `inboxes`) — cada caixa tem uma cor (paleta fixa de 10) que tinge a
  etiqueta do nome na lista/cabeçalho e os balões enviados. Edições mínimas no upstream:
  - `app/models/inbox.rb` — `include Custom::InboxCustomColor` (concern nosso com a paleta + validação).
  - `app/views/api/v1/models/_inbox.json.jbuilder` — `json.custom_color`.
  - `app/controllers/api/v1/accounts/inboxes_controller.rb` — `:custom_color` em `inbox_attributes`.
  - `routes/dashboard/settings/inbox/Settings.vue` — seletor na aba geral.
  - `components/widgets/InboxName.vue` + `components-next/Conversation/InboxName.vue` — etiqueta tingida.
  - `components-next/message/bubbles/Base.vue` (marcador `agent-bubble`) + `components-next/message/Message.vue`
    (regra CSS) + `routes/dashboard/conversation/ConversationView.vue` (variável CSS `--inbox-send-bubble` no root).
  O resto é nosso: `app/models/concerns/custom/inbox_custom_color.rb`, `dashboard/constants/customInboxColors.js`,
  `dashboard/components/custom/InboxColorPicker.vue`, `routes/dashboard/conversation/inboxBubbleStyle.js`, i18n no
  overlay `fazer-ai/locale/<locale>/inboxMgmt.json`. A paleta é duplicada (concern ↔ const JS): manter em sincronia.
  Reverter = tirar o include/linha/param/bindings e dropar a coluna.
- **Item "Painel" na barra lateral** (link externo via `.env`) — item fixo logo abaixo do "Chat Interno",
  visível a todos os agentes, abre a `PANEL_URL` em nova aba; some quando a URL está vazia. Edições mínimas
  no upstream:
  - `app/controllers/dashboard_controller.rb` — `PANEL_URL: ENV.fetch('PANEL_URL', '')` no `app_config`.
    **Leitura direta do `.env`** (como o `FRONTEND_URL`), **não** via `GlobalConfigService.load` nem
    `installation_config.yml`: semear um registro vazio no `InstallationConfig` sombreia o env var
    (`first_or_create!` não atualiza registro existente) e o valor nunca é lido (bug corrigido em `custom.7`).
  - `app/javascript/shared/store/globalConfig.js` — lê `PANEL_URL` → getter `panelURL`.
  - `components-next/sidebar/Sidebar.vue` — item `Panel` no `menuItems` (gate por `panelURL`).
  - `components-next/sidebar/SidebarGroup.vue` + `SidebarGroupHeader.vue` — suporte opcional a link externo
    (props `href`/`target`; aditivo, não muda rota interna).
  - `.env.example` — documenta `PANEL_URL`.
  i18n: chave `SIDEBAR.PANEL` no overlay `fazer-ai/locale/<locale>/settings.json`. Design em
  `docs/superpowers/specs/2026-11-07-sidebar-panel-link-design.md`.
  Reverter = tirar o item/props/getter/config e a chave i18n.
- **Chat Interno em destaque na barra lateral** — o item "Chat Interno" foi movido pra **entre "Caixa de
  Entrada" e "Conversas"** (antes ficava lá embaixo, depois do bloco "Conversas") e ganhou um **ponto vinho**
  (`bg-n-brand`) no ícone quando há não lidas, pra a operação perceber mensagens internas sem tirar o olho do
  atendimento. Edição mínima no upstream, **só** `components-next/sidebar/Sidebar.vue`: reordenar o item
  `InternalChat` + adicionar `getterKeys.badge: 'internalChat/getUnreadCount'` (acende o ponto que o
  `SidebarGroupHeader` já desenha em `bg-n-brand`; `getUnreadCount` retorna número, truthy = aceso). Sem backend,
  sem i18n novo (rótulo `SIDEBAR.INTERNAL_CHAT` já existe). Teste em
  `components-next/sidebar/specs/SidebarGroupHeader.spec.js` (ponto acende/apaga conforme o getter; de quebra o
  mock do `useMapGetter` virou um `ref` fiel). Design em
  `docs/superpowers/specs/2026-12-11-internal-chat-sidebar-prominence-design.md`.
  Reverter = voltar o item `InternalChat` pra depois do grupo `Conversation` e tirar o `getterKeys.badge`.
- **Horário de almoço por caixa** (`custom_lunch_break` jsonb em `inboxes`) — faixa única diária (igual todos os
  dias) dentro do horário comercial; durante ela a caixa é tratada como fechada e a `out_of_office_message`
  existente dispara. Edições mínimas no upstream:
  - `app/models/inbox.rb` — `include Custom::InboxLunchBreak` (depois de `OutOfOffisable`, para o `super`).
  - `app/views/api/v1/models/_inbox.json.jbuilder` — `json.custom_lunch_break`.
  - `app/controllers/api/v1/accounts/inboxes_controller.rb` — `custom_lunch_break` (hash) em `inbox_attributes`.
  - `routes/dashboard/settings/inbox/components/WeeklyAvailability.vue` — monta o `InboxLunchBreak` + payload.
  O resto é nosso: `app/models/concerns/custom/inbox_lunch_break.rb` (estende `out_of_office?`),
  `dashboard/components/custom/InboxLunchBreak.vue`, migration `...add_custom_lunch_break_to_inboxes`
  (idempotente), i18n `INBOX_MGMT.BUSINESS_HOURS.LUNCH_BREAK.*` no overlay `inboxMgmt.json`. Design em
  `docs/superpowers/specs/2026-11-07-inbox-lunch-break-design.md`.
  Reverter = tirar o include/linha/param/binding, apagar os arquivos novos e dropar a coluna.

- `app/services/message_templates/hook_execution_service.rb` — guard `return if message.reaction?` no
  `perform`, para que uma reação (👍/❤️) não dispare out-of-office, greeting nem email-collect. O conector
  nativo grava a reação como `Message` incoming com `content_attributes.is_reaction`, e o `perform` só
  barrava `auto_reply_email?`/`voice_call?` — então uma reação fora do horário comercial disparava a mensagem
  automática. Espelha os guards de reação que já existem em `Message` (`human_response?`, `valid_first_reply?`,
  `set_waiting_since_on_incoming_message`). Spec de regressão em
  `spec/services/message_templates/hook_execution_service_spec.rb`. Candidato a contribuição para a fazer.ai.
  Reverter = tirar a linha do `perform`.
- `app/services/notification/push_notification_service.rb` — `body: notification.push_message_body` no
  `push_message` (payload do **browser push**), que só levava `title`/`tag`/`url` — o FCM já mandava o corpo.
  Faz a notificação do PWA do chat interno mostrar o texto da mensagem ("Fulano: ola"). O `public/sw.js` do
  dashboard só lê `title`, então não muda nada lá. Spec em
  `spec/services/notification/push_notification_service_spec.rb`. Candidato a contribuição para a fazer.ai.
  Reverter = tirar a linha `body:`.
  Também `urgency: 'high'` no mesmo payload (2026-12-12): sem ele o web-push manda `Urgency: normal` e o FCM
  segura a entrega enquanto o Android está em Doze (celular parado de madrugada → notificação chega horas
  depois ou "some"). Reverter = tirar a linha `urgency:`.
- **Kanban nativo (Tarefas de equipe)** — quadros estilo Trello com cartões criados pelos usuários, atribuição
  aos próprios agentes, etiquetas por quadro, prazo, filtros e drag-and-drop. **Substitui** o paywall do Kanban
  Pro da fazer.ai (reusa ícone/rota `kanban_view`). Acesso por quadro: **somente membros** (o papel na conta
  não dá visibilidade — quadro é privado aos membros; `custom.N`, 2026-11-10); só o dono gerencia membros/apaga.
  Sem tempo real na V1 (recarrega ao mudar). Tabelas novas `custom_kanban_*`
  (boards, board_members, columns, cards, labels, card_labels) e models `Custom::Kanban::*` — tudo nosso.
  Edições no upstream:
  - `config/routes.rb` — bloco `namespace :custom { namespace :kanban { resources :boards … } }` (member/collection
    `move`/`reorder`).
  - `app/models/account.rb` — `include Custom::AccountKanban` (concern nosso com `has_many :kanban_boards`).
  - `db/schema.rb` — 6 tabelas `custom_kanban_*` + versão `2026_11_09_143744` (editado à mão porque não há Rails
    local; **um dev com Ruby deve rodar `bundle exec rails db:migrate` e conferir que o schema regenerado é
    idêntico** antes do merge).
  - `routes/dashboard/kanban/Index.vue` — paywall → `<router-view>` host; `kanban.routes.js` — rotas filhas
    (`kanban_view` = lista, `kanban_board` = quadro).
  - `store/index.js` + `store/mutation-types.js` — registro do módulo `kanban` e tipos `SET/ADD/DELETE_KANBAN_*`.
  - i18n overlay `fazer-ai/locale/<locale>/kanban.json` — **chaves de paywall `KANBAN.PAYWALL.*` removidas**,
    substituídas pelas da UI (en/pt_BR/es).
  O resto é arquivo novo nosso: `app/controllers/api/v1/accounts/custom/kanban/*`,
  `app/views/api/v1/accounts/custom/kanban/*`, `app/models/custom/kanban/*`,
  `app/models/concerns/custom/account_kanban.rb`, `dashboard/api/custom/kanban.js`,
  `dashboard/store/modules/custom/kanban.js`, `routes/dashboard/kanban/{BoardList,BoardView}.vue` +
  `components/{KanbanColumn,KanbanCard,CardDialog,BoardMembersDialog}.vue` + `constants.js`. A paleta de cores das
  etiquetas é duplicada (model `Custom::Kanban::Label::PALETTE` ↔ `constants.js` `KANBAN_LABEL_PALETTE`): manter em
  sincronia. Specs de backend validados **só na CI** (sem Ruby local). Design/plano em `docs/superpowers/`
  (`specs/2026-11-09-kanban-team-tasks-design.md`, `plans/2026-11-09-kanban-team-tasks.md`).
  Reverter = tirar o bloco de rotas, o include no Account, a troca do Index.vue/rotas, o registro no store e os
  tipos, restaurar as chaves de paywall no `kanban.json`, dropar as 6 tabelas e apagar os arquivos novos.
  **Fase 2 (tempo real + comentários + anexos)** — tabela nova `custom_kanban_card_comments` (+ model
  `Custom::Kanban::CardComment`), `has_many :comments` + `has_many_attached :files` (limite 40 MB) no
  `Custom::Kanban::Card`. Controllers novos `comments` e `attachments` aninhados em `cards`; o payload do
  cartão (`_card.json.jbuilder`) passa a trazer `comments[]` e `attachments[]`. Tempo real por um
  `after_action :broadcast_board_update` no `base_controller` do Kanban (reusa o `ActionCableBroadcastJob`
  existente, evento `kanban.board.updated`, para os `pubsub_token` dos membros) — um broadcast por request.
  Edições mínimas no upstream: `config/routes.rb` (comments/attachments), `db/schema.rb` (tabela + versão
  `2026_11_09_151230`), `app/javascript/dashboard/helper/actionCable.js` (uma linha no mapa `events` +
  handler `onKanbanBoardUpdated` → `kanban/onBoardUpdated`). Resto é nosso:
  `controllers/.../kanban/{comments,attachments}_controller.rb`, `views/.../kanban/{comments,attachments}/
  show.json.jbuilder`, `models/custom/kanban/card_comment.rb`, `routes/dashboard/kanban/components/
  {CardComments,CardAttachments}.vue`, actions no store (`createComment`/.../`onBoardUpdated`), i18n
  `KANBAN.COMMENTS.*`/`KANBAN.ATTACHMENTS.*`. "Quem anexou" = `blob.metadata['uploaded_by']`. O tempo real vai
  só para os `member_users` do quadro (quadro privado; ver abaixo). Design/plano em `docs/superpowers/`
  (`*-kanban-phase2-*`). Reverter = dropar a tabela, tirar as rotas/`after_action`/linha do actionCable e apagar
  os arquivos novos.
  - **Quadros privados** (`custom.N`, 2026-11-10) — acesso a um quadro é **só de seus membros**; o papel na
    conta (`administrator`/`agent`) deixou de dar visibilidade. Edições mínimas no upstream (ambas nossas):
    `app/models/custom/kanban/board.rb` (scope `accessible_by` sem a cláusula de admin) e
    `app/controllers/api/v1/accounts/custom/kanban/base_controller.rb` (`board_update_tokens` → só
    `member_users`). Specs invertidos (board/boards_controller/broadcast). Design em
    `docs/superpowers/specs/2026-11-10-kanban-private-boards-design.md`. Reverter = restaurar a cláusula de
    admin no scope e o cruzamento com `administrator` no broadcast.
  - **Fase 3 (visual Trello + múltiplos responsáveis)** (`custom.N`, 2026-11-10) — card único `assignee_id`
    vira **vários responsáveis** (tabela nova `custom_kanban_card_assignees` + model
    `Custom::Kanban::CardAssignee`; `has_many :assignees, through:` no `Card`), restritos a **membros do
    quadro** (o dono já é membro). Migration idempotente faz backfill do `assignee_id` e **dropa a coluna**.
    Visual: card estilo Trello (etiquetas como pills com nome, avatares empilhados dos responsáveis, badge de
    prazo vermelho quando vencido, ícones de descrição/comentários/anexos); diálogo do card **largo em 2
    colunas** (`Dialog width="4xl"`): card à esquerda, thread de comentários à direita; coluna com contador +
    botão `＋` no topo; barra de topo com filtro por responsável (membros) + atalho **"Meus cards"**. Edições
    no upstream: `db/schema.rb` (tabela `custom_kanban_card_assignees` + versão `2026_11_10_120000`; remoção da
    coluna `assignee_id` de `custom_kanban_cards` — **um dev com Ruby roda `db:migrate` e confere o schema
    regenerado**). Arquivos editados (nossos): `models/custom/kanban/card.rb`,
    `controllers/.../kanban/cards_controller.rb` (`assignee_ids` + validação de pertencimento),
    `views/.../boards/_card.json.jbuilder` (`assignee_ids`), `views/.../boards/show.json.jbuilder` (embarca
    `members` com avatar), `routes/dashboard/kanban/{BoardView.vue,components/{KanbanCard,KanbanColumn,CardDialog}.vue}`,
    i18n `KANBAN.CARD.{ASSIGNEES,IN_COLUMN}` + `KANBAN.FILTERS.MY_CARDS` no overlay (removida a chave singular
    `CARD.ASSIGNEE`). Arquivos novos (nossos): `models/custom/kanban/card_assignee.rb`, migration
    `...add_card_assignees_to_kanban`, `routes/dashboard/kanban/cardDateFormat.js`,
    `routes/dashboard/kanban/components/AssigneePicker.vue`. Specs de backend só na CI. Design/plano em
    `docs/superpowers/` (`specs/2026-11-10-kanban-visual-refresh-multi-assignee-design.md`,
    `plans/2026-11-10-kanban-visual-refresh-multi-assignee.md`). Reverter = dropar a tabela (restaurar
    `assignee_id`), reverter os arquivos editados e apagar os novos.
  - **Fase 4 (polish de UI)** (`custom.N`, 2026-11-10) — três melhorias: (1) **cor por coluna** — coluna nova
    `custom_kanban_columns.custom_color` (string, nullable), validada contra `Custom::InboxCustomColor::PALETTE`
    (reusa a paleta da "cor por caixa", sem 3ª cópia no backend); o cabeçalho da coluna ganha faixa tingida
    (`:style` dinâmico) + seletor que **reusa `components/custom/InboxColorPicker.vue`** num popover; editável por
    qualquer membro. (2) **filtros compactos** — cabeçalho do quadro numa linha só (só restyle no `BoardView`).
    (3) **editor rico com imagem inline** na descrição e nos comentários — **reusa `FullEditor.vue`** (ProseMirror,
    menu `ARTICLE_EDITOR_MENU_OPTIONS`, já faz colar/upload de imagem → `/api/v1/accounts/:id/upload` → markdown
    `![](url)`); exibição dos comentários via `useMessageFormatter`/`MessageFormatter` (`v-html`). Os campos
    `description` e `content` (ambos `text`) passam a guardar **markdown** — **sem migration de dados**, texto puro
    antigo é markdown válido. Edições upstream: só `db/schema.rb` (coluna `custom_color` + versão
    `2026_11_10_160000`; dev com Ruby confere o schema regenerado). Arquivos editados (nossos):
    `models/custom/kanban/column.rb`, `controllers/.../kanban/columns_controller.rb`,
    `views/.../boards/_column.json.jbuilder`, `routes/dashboard/kanban/{BoardView,components/{KanbanColumn,
    CardDialog,CardComments}}.vue`, `kanban.json` (chave `COLUMN.COLOR`, 3 locais). Arquivo novo: migration
    `...add_custom_color_to_kanban_columns`. Specs de backend só na CI. Design/plano em `docs/superpowers/`
    (`*-kanban-ui-polish-phase4*`). Reverter = dropar a coluna `custom_color`, reverter os arquivos editados.
  - **Fase 5 (redesign do diálogo do cartão, estilo Trello)** (`custom.N`, 2026-11-11) — barra de ação "Adicionar"
    (Etiqueta · Data · Anexo) abaixo do título; **prazo em pill** (data + ✕, vermelho só quando vencido); **UI de
    etiquetas** (`LabelPicker.vue` novo: criar/editar/excluir + toggle — o backend já tinha `labels`
    create/update/destroy, faltava só `updateLabel` no store/API); **anexos reformulados** (miniatura/ícone + nome
    + tamanho + botão "Adicionar anexo" no lugar do `<input file>` nativo — payload ganha `byte_size`); **composer
    de comentário mais visível** (fundo/borda) e **scroll independente** (cartão e comentários rolam separados: o
    diálogo vira `h-full` com cada coluna `overflow-y-auto`); **rodapé** Salvar/Excluir restilizado. Único arquivo
    de backend: `_card.json.jbuilder` (`byte_size`). Arquivos nossos: novo `components/LabelPicker.vue`; editados
    `components/{CardDialog,CardComments,CardAttachments}.vue`, `api/custom/kanban.js`,
    `store/modules/custom/kanban.js`, `kanban.json` (chaves `ACTIONS.*`, `LABELS.*`, `ATTACHMENTS.ADD`; 3 locais).
    Sem schema/rota nova. Checklist ficou **fora** (fase própria). Design/plano em `docs/superpowers/`
    (`*-kanban-card-dialog-redesign*`). Reverter = reverter os arquivos editados e apagar o `LabelPicker`.
- **Arquivar conversas** (`custom_archived` boolean em `conversations`) — flag compartilhada por conta,
  independente do status da conversa (aberta, resolvida, pendente); conversas arquivadas somem das três abas
  normais (Minhas/Não atribuídas/Todos) e aparecem apenas na nova aba **"Arquivadas"** da `ChatList`; mensagem
  nova numa conversa arquivada **não** a reabre nem a tira de Arquivadas; os badges das abas normais contam
  só não-arquivadas (`meta` deliberadamente sem `archived`). Tempo real via `conversation.updated` (campo em
  `list_of_keys` do `Conversation`). Edições mínimas no upstream:
  - `db/schema.rb` — coluna `custom_archived` (boolean, default false, not null) + índice parcial + versão
    `2026_11_16_142827` (**um dev com Ruby roda `bundle exec rails db:migrate` e confere o schema regenerado**).
  - `app/finders/conversation_finder.rb` — método `filter_by_archived` (escopo das 3 abas normais exclui
    arquivadas; aba Arquivadas passa `archived: true`).
  - `app/models/conversation.rb` — `custom_archived` em `list_of_keys` para o broadcast de `conversation.updated`.
  - `app/views/api/v1/conversations/partials/_conversation.json.jbuilder` — `json.custom_archived`.
  - `app/presenters/conversations/event_data_presenter.rb` — `custom_archived` em `push_data`.
  - `config/routes.rb` — `resource :custom_archive` aninhado em conversas (create = arquivar, destroy =
    desarquivar).
  - `app/javascript/dashboard/api/inbox/conversation.js` — param `archived` no `get` + métodos `archive`/
    `unarchive`; `meta` deliberadamente sem `archived`.
  - `app/javascript/dashboard/store/modules/conversations/helpers.js` — `filterByArchived` em `applyPageFilters`.
  - `app/javascript/dashboard/store/modules/conversations/actions.js` — action `toggleConversationArchived`.
  - `app/javascript/dashboard/components/ChatList.vue` — 4ª aba "Arquivadas" + `archived` em
    `conversationFilters`, `assigneeType=all` fixo na aba arquivadas + `provide` do flag para filhos.
  - `app/javascript/dashboard/components/ConversationItem.vue` — `inject` + wiring do `archived`.
  - `app/javascript/dashboard/components/widgets/conversation/contextMenu/Index.vue` — item
    Arquivar/Desarquivar no menu de contexto do cartão.
  - `app/javascript/dashboard/components/widgets/conversation/MoreActions.vue` — item no menu de mais ações
    do cabeçalho da conversa aberta.
  Arquivos novos (nossos): `db/migrate/20261116142827_add_custom_archived_to_conversations.rb`,
  `app/controllers/api/v1/accounts/conversations/custom_archives_controller.rb`, i18n no overlay
  `fazer-ai/locale/<locale>/chatlist.json` (aba "Arquivadas") e `conversation.json` (ações de arquivar/
  desarquivar). Specs de backend só na CI. Design/plano em `docs/superpowers/`
  (`specs/2026-11-16-archived-conversations-design.md`, `plans/2026-11-16-archived-conversations.md`).
  Reverter = dropar a coluna `custom_archived` (e a migration), reverter as edições nos arquivos upstream
  acima, apagar o controller e os arquivos novos.
  - **v2 — posicionamento na sidebar + contagem real** (2026-11-16): `archived_count` global (ignora status e
    atribuição) exposto pelo `ConversationFinder` e pelo `meta` da listagem; a 4ª aba da `ChatList` vira ícone
    de arquivo (`i-lucide-archive`) com badge real (`archivedCount > 0`); a visão arquivadas manda
    `status: undefined` e esconde o dropdown de status (a lista traz abertas e resolvidas juntas); prop `archived`
    na rota força a aba sem depender de estado local; item **"Arquivadas"** adicionado ao submenu "Conversas"
    da barra lateral com o mesmo badge. Edições mínimas no upstream:
    - `app/finders/conversation_finder.rb` — `set_up` aplica status por **último** (depois dos demais filtros);
      snapshot `@archived_count_scope` antes do filtro de status/atribuição; método `archived_count` público
      (aplica só `filter_by_archived(true)` sobre o snapshot); `archived_count` incluído no hash de contadores.
    - `app/views/api/v1/conversations/meta.json.jbuilder` + `index.json.jbuilder` — `json.archived_count`.
    - `app/javascript/dashboard/store/modules/conversationStats.js` — estado `archivedCount` lido da mutation
      `SET_CONV_TAB_META`.
    - `app/javascript/dashboard/components/ui/Tabs/TabsItem.vue` — prop `icon` opcional (string, default `''`);
      quando preenchida, renderiza um `<span>` com o ícone no lugar do nome (aditivo, sem quebrar abas existentes).
    - `app/javascript/dashboard/components/widgets/ChatTypeTabs.vue` — repassa as props `icon` e `show-badge`
      para o `TabsItem`.
    - `app/javascript/dashboard/components/ChatList.vue` — aba arquivadas usa `icon="i-lucide-archive"` e
      `showBadge: archivedCount > 0`; visão arquivadas passa `status: undefined` e esconde o filtro de status;
      prop `archived` (booleana, via rota) forçando a aba + watch bidirecional (sair da visão reseta a aba, pois
      o `ConversationView` é reusado sem `:key`).
    - `app/javascript/dashboard/routes/dashboard/conversation/conversation.routes.js` — rotas
      `conversation_archived` e `conversation_through_archived`; `ConversationView.vue` recebe e repassa a
      prop `archived` para o `ChatList`.
    - `app/javascript/dashboard/components-next/sidebar/Sidebar.vue` — item "Arquivadas" no submenu
      "Conversas" com badge do `archivedCount`.
    i18n: chave `SIDEBAR.ARCHIVED_CONVERSATIONS` no overlay `fazer-ai/locale/<locale>/settings.json`
    (en/pt_BR/es). Design/plano v2 em `docs/superpowers/`
    (`specs/2026-11-16-archived-v2-placement-design.md`, `plans/2026-11-16-archived-v2-placement.md`).
    Reverter = tirar a prop `icon`, as rotas v2, o item da sidebar, `archived_count` do finder/meta/store e a
    independência de status (a v1 segue funcionando).
  - **Réplicas de grupo** (sync `.165`, 2026-12-15): a fazer.ai pôs `ConversationFinder::GroupConsolidation` na
    frente do finder, com contador próprio das abas. Para ele não contar arquivadas, o `perform` chama
    `count_outside_archive` (estreita `@conversations` a `custom_archived: false` em volta do
    `set_count_for_all_conversations`, que voltou a ser **idêntico ao upstream**); `archived_count` conta
    `DISTINCT Consolidation::KEY_SQL` na lista consolidada (grupo arquivado em 2 caixas = 1). O
    `custom_archives_controller` arquiva/desarquiva **todas as réplicas visíveis** do grupo
    (`Consolidation.visible_replicas`), senão o grupo continuava nas abas normais pela outra réplica.

## Gotchas conhecidos do fork

- Primeiro deploy numa base nova falha com `rails hook exited with status 1` (o `post_start` de branding roda antes
  das migrations); redeploy resolve.
- `FRONTEND_URL` precisa ser o domínio público real; com URL errada, áudio e anexos não carregam (mixed content).
- Ligações: rotas e o job `Whatsapp::ConnectorCallReconcileJob` estão em `enterprise/` → imagem `-ee` em **rails e
  sidekiq**, feature `channel_voice` na conta, `WAC_CALLS_UDP_PORT` + porta UDP publicada, `WAC_CALLS_PUBLIC_IP` atrás de NAT.
- Grupos: `WHATSAPP_GROUPS_ENABLED=true` em rails e sidekiq. Cada participante vira contato (LID, sem telefone).
- O nativo grava o telefone como o WhatsApp entrega (celular BR muitas vezes **sem o 9º dígito**) e regrava o do
  contato a cada mensagem. A busca de contato casa as duas formas (`Whatsapp::Session::PhoneMatch`).
- Reação vira `Message` com `content_attributes.is_reaction` e dispara `message_created` no webhook.
- Importação de histórico é silenciosa (sem webhook/notificação); mídia antiga vem sem arquivo.
