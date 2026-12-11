# Chat Interno em destaque na barra lateral

**Data:** 2026-12-11
**Status:** Aprovado (brainstorming)
**Tipo:** Melhoria de UX (fork)

## Problema

A operação fica focada no meio (lista de conversas) e na direita (atendimento aberto).
Quando pinga uma mensagem no **Chat Interno**, ninguém percebe, por dois motivos:

1. O item "Chat Interno" fica **lá embaixo** na barra lateral (depois de todo o bloco
   "Conversas": Todas/Menções/Participando/Não atendidas/Arquivadas/Pastas/Times/Canais/Etiquetas).
2. O aviso de não lidas que **já existe** é um **número cinza discreto** (`bg-n-slate-4`),
   fácil de ignorar.

A barra lateral está sempre visível (confirmado com o usuário), então o aviso só precisa
ficar **mais alto e mais chamativo** — não é preciso um indicador novo em outra área.

## Decisão

Mudança mínima, só na barra lateral, sem backend:

1. **Reposicionar** o item "Chat Interno" para **entre "Caixa de Entrada" e "Conversas"**
   (logo abaixo do item `Inbox`/Notificações, acima do grupo `Conversation`).
2. **Ponto vinho no ícone** quando houver mensagem não lida — reaproveita o indicador que o
   `SidebarGroupHeader` já desenha em `bg-n-brand` (o token de marca do fork, vinho `#9F1239`).
   Hoje ele não acende no Chat Interno só porque falta a chave `badge` nos `getterKeys`.

O número de não lidas (pílula) **continua como está** (cinza) — o usuário optou por só o
ponto vinho (opção A). Recolorir o número foi descartado para não mexer em
`SidebarGroup.vue`/`SidebarGroupHeader.vue` nem afetar o contador de Notificações, que usa o
mesmo mecanismo.

### Resultado visual

```
📥 Caixa de Entrada
💬 Chat Interno        ← novo lugar; ícone com ponto vinho + número (cinza) quando há não lida
💬 Conversas
     Todas as conversas
     ...
```

## Implementação

Arquivo único: `app/javascript/dashboard/components-next/sidebar/Sidebar.vue`.

1. **Mover** o objeto do item `InternalChat` (hoje depois do grupo `Conversation`) para a
   posição logo após o item `Inbox` e antes do item `Conversation`, dentro do array `menuItems`.
2. **Adicionar** a chave `badge` nos `getterKeys` do item, apontando para o mesmo getter da
   contagem (número > 0 → ponto aceso):

   ```js
   {
     name: 'InternalChat',
     label: t('SIDEBAR.INTERNAL_CHAT'),
     icon: 'i-lucide-messages-square',
     to: accountScopedRoute('internal_chat_home'),
     activeOn: [
       'internal_chat',
       'internal_chat_home',
       'internal_chat_channel',
       'internal_chat_dm',
       'internal_chat_thread',
       'internal_chat_drafts',
     ],
     getterKeys: {
       count: 'internalChat/getUnreadCount',
       badge: 'internalChat/getUnreadCount',
     },
   },
   ```

### Por que funciona sem mexer em mais nada

- `SidebarGroupHeader.vue` já tem `const showBadge = useMapGetter(props.getterKeys.badge)` e
  renderiza `<span v-if="showBadge" class="... bg-n-brand ...">` (o ponto vinho). Como
  `getUnreadCount` retorna um número, `showBadge` é "truthy" quando há não lidas e "falsy" (0)
  quando não há.
- A reatividade em tempo real já existe: o item mostra a contagem hoje, logo o getter já
  atualiza quando chega mensagem (via o canal do chat interno). Reposicionar e acender o ponto
  não muda nada disso.
- `Sidebar.vue` instancia os itens com `<SidebarGroup v-bind="item" ...>`, então a chave extra
  em `getterKeys` flui normalmente.

## i18n

Nenhuma chave nova — o rótulo já é `SIDEBAR.INTERNAL_CHAT` (upstream).

## Testes

Spec de frontend (`Sidebar` ou um teste focado nos `menuItems`):

- O item `InternalChat` aparece **entre** `Inbox` e `Conversation` na ordem dos itens de topo.
- `getterKeys.badge` do item aponta para `internalChat/getUnreadCount` (gatilho do ponto).
- Com `internalChat/getUnreadCount > 0`, o `SidebarGroupHeader` do Chat Interno renderiza o
  ponto `bg-n-brand`; com `0`, não renderiza.

Não há mudança de backend, então não há spec de Ruby.

## Fork / sync

- Edição no upstream: **só** `components-next/sidebar/Sidebar.vue` (reordenar o item +
  `getterKeys.badge`). Já editamos esse arquivo para o item "Painel" e para "Arquivadas", então
  é superfície conhecida.
- Registrar em "Mudanças nossas" no `.claude/CLAUDE.md`.
- **Reverter** = voltar o item `InternalChat` para a posição original (depois do grupo
  `Conversation`) e remover a chave `getterKeys.badge`.

## Fora de escopo (YAGNI)

- Indicador do Chat Interno dentro da área de conversas (cabeçalho da lista) — fica como
  incremento futuro **se** a operação ainda reclamar que não vê, mesmo com o item no topo e o
  ponto vinho.
- Número de não lidas em vinho (opção B) — descartado nesta iteração.
- Som/toast ao chegar mensagem interna.
