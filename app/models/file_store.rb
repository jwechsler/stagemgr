class FileStore < ApplicationRecord
  belongs_to :user, inverse_of: :file_stores
  has_one_attached :datafile

  FILE_WORKERS = (
    IMPORT, REPORT =
      "import", "report"
  )

  FILE_FORMATS = (
    TRG_LIST_IMPORT_FORMAT, MAILING_CARD_IMPORT_FORMAT, SEATMAP_GEOMETRY, EXTERNAL_CONTACT_FORMAT, BULK_ORDER_FORMAT, DONATION_LEVELS_IMPORT_FORMAT =
      "TRGArts List Import", "Mailing Card Format", "Seatmap Geometry", "External Contact Format", "Bulk Order Format",
"Donation Levels Import Format")

  # Added to the notes of an attendee export made while MyEmma could not be read
  # (Report#opted_in_members_by_email).
  OPT_INS_UNREADABLE_NOTICE =
    'MyEmma could not be read, so this file was made without complete email opt-in information: ' \
    'customers who opted in may be marked as not opted in, have no email address, or be left out. ' \
    'Generate it again later.'.freeze

  # How far a derived image (a resized variant, a preview) is followed back to
  # the file it was made from.
  DERIVED_BLOB_DEPTH = 3

  # The file goes with its record: its data is removed from storage as the
  # record is destroyed, not by a later job.
  before_destroy :remember_stored_blob, prepend: true
  after_destroy_commit :remove_stored_blob

  # Whether the blob is a stored file's data, or an image derived from one.
  # A blob that is also attached elsewhere still counts, and so does a blob
  # that is attached to nothing: a public image always belongs to a record.
  def self.holds_blob?(blob, depth = 0)
    return false if blob.nil?

    attached_to = ActiveStorage::Attachment.where(blob_id: blob.id).pluck(:record_type, :record_id)
    return true if attached_to.empty?
    return true if attached_to.any? { |type, _id| type == polymorphic_name }
    return false if depth >= DERIVED_BLOB_DEPTH

    attached_to.any? do |type, id|
      source = case type
               when 'ActiveStorage::VariantRecord' then ActiveStorage::VariantRecord.find_by(id: id)&.blob
               when 'ActiveStorage::Blob' then ActiveStorage::Blob.find_by(id: id)
               end
      holds_blob?(source, depth + 1)
    end
  end

  # The same question for a storage key. Variants made without a record of
  # their own are stored under variants/<key of the original>/.
  def self.holds_blob_key?(key)
    original_key = key.to_s[%r{\Avariants/([^/]+)/}, 1]
    blob = ActiveStorage::Blob.find_by(key: key.to_s)
    blob ||= ActiveStorage::Blob.find_by(key: original_key) if original_key
    holds_blob?(blob)
  end

  def is_trg_list_format?
    true
  end

  def is_mailing_card_format?
    true
  end

  # The warning in the notes, shown apart from the rest of them; nil when none.
  def opt_ins_notice
    OPT_INS_UNREADABLE_NOTICE if notes.to_s.end_with?(OPT_INS_UNREADABLE_NOTICE)
  end

  def notes_without_notice
    notes.to_s.delete_suffix(OPT_INS_UNREADABLE_NOTICE).strip
  end

  def path
    ActiveStorage::Blob.service.path_for(datafile.key)
  end

  def file_name
    datafile.filename.to_s
  end

  def file_size
    datafile.byte_size
  end

  private

  def remember_stored_blob
    @stored_blob = datafile.blob
  end

  # Images derived from the file go first, then the file itself. The data
  # leaves storage even if the blob record has to stay.
  def remove_stored_blob
    blob = @stored_blob
    return if blob.nil?

    derived = blob.variant_records.filter_map { |variant| variant.image.blob }
    derived << blob.preview_image.blob if blob.preview_image.attached?
    [blob, *derived].each do |stored|
      stored.purge
      stored.delete
    end
  end
end
