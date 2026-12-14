class MakeMemberTicketClassesPhysicalOnly < ActiveRecord::Migration[7.2]
  # Member and member-friend tickets are handed over at the box office against
  # the member's pass, so they must never go out as digital tickets. Digital
  # tickets made in_person mean "digital where the venue offers it", so this
  # moves the member classes to physical_only before any venue offers it.
  #
  # Covers ticket_classes and default_ticket_classes (new productions copy the
  # defaults). Only in_person rows change: a class already set to virtual or
  # other keeps its value. The comp class some membership offers use is left
  # out on purpose. Plain SQL: no callbacks, updated_at untouched.
  MEMBER_CLASS_CODES = %w[
    MEMBER MEMBER20 MEMBER2019 STUMEMBER
    MEMBERFRIEND MEMBERFRIEND20 STUMEMBERFRIEND
  ].freeze

  TABLES = %w[ticket_classes default_ticket_classes].freeze

  def up
    codes = MEMBER_CLASS_CODES.map { |code| connection.quote(code) }.join(', ')
    TABLES.each do |table|
      execute(<<~SQL.squish)
        UPDATE #{table} SET admission = 'physical_only'
        WHERE admission = 'in_person' AND class_code IN (#{codes})
      SQL
    end
  end

  # A class set to Physical Only by hand cannot be told apart from one this
  # migration changed, so there is nothing safe to undo.
  def down; end
end
