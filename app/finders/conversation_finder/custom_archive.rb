# [fazer.ai fork] The "Arquivadas" bucket of the conversation list (`conversations.custom_archived`):
# archived conversations leave the normal tabs and their badges, and the archived list ignores
# status. ConversationFinder#perform and #set_up call these; the scope they read is snapshotted in
# set_up (`@archived_count_scope`) before the status filter.
module ConversationFinder::CustomArchive
  private

  def filter_archived?
    ActiveModel::Type::Boolean.new.cast(params[:archived]) || false
  end

  # A WhatsApp group is one entry in a consolidated list however many of its replicas are archived,
  # so it counts once there too.
  def archived_count
    archived = @archived_count_scope.where(custom_archived: true)
    return archived.count unless Whatsapp::Groups::Consolidation.list?(params)

    archived.unscope(:order).pick(Arel.sql("COUNT(DISTINCT #{Whatsapp::Groups::Consolidation::KEY_SQL})")) || 0
  end

  def filter_by_archived
    @conversations = @conversations.where(custom_archived: filter_archived?)
  end

  # The tab badges count only what the normal tabs list. Narrowing @conversations around the call
  # keeps every counter out of the archive: the finder's own and the one the WhatsApp group
  # consolidation (ConversationFinder::GroupConsolidation) puts in front of it.
  def count_outside_archive
    scope = @conversations
    @conversations = scope.where(custom_archived: false)
    set_count_for_all_conversations
  ensure
    @conversations = scope
  end
end
