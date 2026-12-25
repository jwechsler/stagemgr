class AddressTag < ApplicationRecord
  # The patron's id in a theater's own system: one per theater, kept by that
  # theater's users and by staff, and matched by imports.
  EXTERNAL_ID = 'External ID'
  # Little Green Light constituent id, on the default theater (see LglLinkable).
  LGL_ID = 'LGL ID'
  # Why this address needs a human to reconcile it with LGL.
  LGL_REVIEW = 'LGL Review'
  # LYBUNT or SYBUNT from the address's LGL gift history (see Lgl::GiftHistory).
  LGL_LAPSED = 'LGL Lapsed'
  # System-written bookkeeping, not patron notes: the house report never prints them.
  # System identifiers, not shown in the order pages' Buyer box.
  ORDER_PAGE_HIDDEN_LABELS = [EXTERNAL_ID, LGL_ID].freeze
  HOUSE_REPORT_IGNORED_LABELS = [EXTERNAL_ID, LGL_ID, LGL_REVIEW, LGL_LAPSED].freeze
  # Labels written by the donor system. Box office staff and administrators
  # see and edit tags with these labels; theater users do not.
  STAFF_ONLY_LABELS = [LGL_ID, LGL_REVIEW, LGL_LAPSED].freeze

  # Compared the way the database compares labels, since that is how the
  # tags are looked up: without regard to case, accents or characters the
  # column's collation ignores. Plain printable text is compared here; any
  # other spelling is put to the database.
  def self.staff_only_label?(label)
    text = label.to_s
    return true if STAFF_ONLY_LABELS.any? { |staff_only| staff_only.casecmp?(text.strip) }
    return false if text.match?(/\A[\x20-\x7E]*\z/)

    collation = columns_hash['tag_label'].collation
    collate = collation ? "COLLATE #{collation}" : ''
    connection.select_value(
      sanitize_sql_array(["SELECT 1 FROM DUAL WHERE CONVERT(? USING utf8mb4) #{collate} IN (?)",
                          text.scrub.strip, STAFF_ONLY_LABELS])
    ).present?
  end

  # Every LGL tag belongs to the default theater (see LglLinkable). With no
  # default theater there are no LGL tags, so the scope is empty.
  scope :lgl, lambda { |label|
    theater_id = Theater.default_theater&.id
    theater_id ? where(tag_label: label, theater_id: theater_id) : none
  }

  def self.lgl_theater_id!
    Theater.default_theater&.id || raise(ActiveRecord::RecordNotFound, 'LGL tags need a default theater')
  end

  validates :address, presence: true

  belongs_to :theater, optional: true
  belongs_to :address, inverse_of: :address_tags

  def staff_only?
    AddressTag.staff_only_label?(tag_label)
  end

  def to_s
    "#{tag_label} = '#{tag_value}'"
  end
end
