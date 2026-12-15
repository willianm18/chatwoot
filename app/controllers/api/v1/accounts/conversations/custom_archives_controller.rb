# [fazer.ai fork] Arquiva/desarquiva a conversa. É um estado compartilhado pela conta
# (`conversations.custom_archived`), independente do status: a conversa some das listas
# normais e só aparece na aba "Arquivadas", e não volta sozinha quando chega mensagem nova.
class Api::V1::Accounts::Conversations::CustomArchivesController < Api::V1::Accounts::Conversations::BaseController
  def create
    update_archived(true)
    render partial: 'api/v1/conversations/partials/conversation', formats: [:json], locals: { conversation: @conversation }
  end

  def destroy
    update_archived(false)
    render partial: 'api/v1/conversations/partials/conversation', formats: [:json], locals: { conversation: @conversation }
  end

  private

  # A WhatsApp group the person sees in several inboxes is one entry in the list, shown through its
  # most active replica (Whatsapp::Groups::Consolidation). Archiving only the replica on screen would
  # leave the group in the normal tabs through another one, so every replica they see moves together.
  def update_archived(archived)
    replicas = Whatsapp::Groups::Consolidation.visible_replicas(@conversation, pundit_user).presence || [@conversation]
    Conversation.transaction do
      replicas.each { |conversation| conversation.update!(custom_archived: archived) }
    end
  end
end
