# Forwards one or more messages from a native WhatsApp conversation to another contact,
# re-sending the content (and media) through the normal outgoing pipeline. There is no
# "forwarded" marker on the current connector, so this re-sends the content as the backlog
# anticipated for the Cloud API.
#
# Accepts a list of message ids from the start so the Phase 2 multi-select UI needs no
# backend change — it only has to send more ids.
class Custom::Messages::ForwardService
  # `source_conversations` are where the forwarded messages may live: the conversation itself, or,
  # for a WhatsApp group read in its consolidated timeline, every replica the person sees, since a
  # message shown there can be any replica's row.
  pattr_initialize [:conversation!, :message_ids!, :target_contact!, :user!, :source_conversations]

  FORWARDABLE_FILE_TYPES = %w[image audio video file].freeze

  def perform
    validate_source_inbox!
    validate_target_contact!
    messages = load_forwardable_messages!
    target_conversation = resolve_target_conversation!
    messages.each { |message| forward(message, target_conversation) }
    target_conversation
  end

  private

  def source_inbox
    @source_inbox ||= conversation.inbox
  end

  def validate_source_inbox!
    channel = source_inbox.channel
    return if channel.is_a?(Channel::Whatsapp) && (channel.session_provider? || channel.provider == 'baileys')

    raise ArgumentError, 'Forwarding is only available on native WhatsApp inboxes'
  end

  # A native WhatsApp contact is addressed by its contact_inbox source_id. An individual
  # needs a phone number to derive one; a group is addressed by its JID and already has a
  # thread, so it is accepted without a phone.
  def validate_target_contact!
    return if target_contact.group_type_group?

    raise ArgumentError, 'This contact has no phone number' if target_contact.phone_number.blank?
  end

  # Keeps the order the caller listed, and refuses the whole request if any id is not
  # forwardable — a partial forward is worse than an error the agent can act on.
  def load_forwardable_messages!
    sources = source_conversations.presence || [conversation]
    messages = Message.where(conversation_id: sources.map(&:id), id: message_ids).index_by(&:id)
    message_ids.map do |id|
      message = messages[id.to_i]
      raise ArgumentError, "Message #{id} is not in this conversation" if message.blank?
      raise ArgumentError, "Message #{id} cannot be forwarded" unless forwardable?(message)

      message
    end
  end

  def forwardable?(message)
    return false if message.private?
    return false if message.reaction?
    return false if message.deleted?
    return false if message.content_attributes['is_unsupported']
    return false unless message.incoming? || message.outgoing?

    forwardable_payload?(message)
  end

  def forwardable_payload?(message)
    message.content.present? || copyable_attachments(message).any?
  end

  def copyable_attachments(message)
    message.attachments.select { |attachment| FORWARDABLE_FILE_TYPES.include?(attachment.file_type) }
  end

  # WhatsApp is one chat per contact, so the forward lands in the contact's existing
  # conversation when there is one and only opens a new one otherwise. Match on the
  # conversation directly rather than on a freshly derived source_id: BR numbers arrive
  # with and without the 9th digit, so `phone_number.delete('+')` can miss the source_id
  # the existing contact_inbox already holds and open a duplicate conversation.
  def resolve_target_conversation!
    return resolve_group_conversation! if target_contact.group_type_group?

    existing = target_contact.conversations.where(inbox: source_inbox).order(:created_at).last
    return existing if existing

    contact_inbox = ::ContactInboxWithContactBuilder.new(
      inbox: source_inbox,
      contact_attributes: {
        name: target_contact.name,
        phone_number: target_contact.phone_number,
        identifier: target_contact.identifier,
        email: target_contact.email
      }.compact
    ).perform
    raise ArgumentError, 'Could not resolve a WhatsApp contact for the target' if contact_inbox.blank?

    ::ConversationBuilder.new(params: {}, contact_inbox: contact_inbox).perform
  end

  # A group is addressed only by its already-synced thread; there is no phone to build a new
  # contact_inbox from. Where groups file in replicas (Whatsapp::Groups::Replicas), that thread is
  # the inbox's replica, and only while the inbox's number is still in the group with the group on
  # there: the inbox's older group conversations are read-only.
  def resolve_group_conversation!
    if Whatsapp::Groups::Replicas.group?(target_contact)
      replica = Conversation.group_replicas.where(account_id: source_inbox.account_id, inbox: source_inbox, contact: target_contact)
                            .order(:id).last
      return replica if replica && Whatsapp::Groups::Replicas.reply_open?(replica)

      raise ArgumentError, 'This group cannot receive messages from this inbox'
    end

    existing = target_contact.conversations.where(inbox: source_inbox).order(:created_at).last
    return existing if existing

    raise ArgumentError, 'This group has no conversation on this inbox to forward into'
  end

  def forward(message, target_conversation)
    ::Messages::MessageBuilder.new(user, target_conversation, build_params(message)).perform
  end

  def build_params(message)
    {
      message_type: 'outgoing',
      content: message.content,
      attachments: copyable_attachments(message).map { |attachment| attachment.file.blob },
      # Custom flag, not the upstream `forwarded_message_id`: that one is the EMAIL-forward
      # mechanism (MessageBuilder#forwarded_attachments looks the id up in the TARGET
      # conversation and #validate_forward requires an email inbox), so it breaks a
      # cross-conversation WhatsApp forward. A future "forwarded" label reads this flag.
      content_attributes: { forwarded: true }
    }.with_indifferent_access
  end
end
