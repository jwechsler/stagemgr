class Theater < ApplicationRecord
  # @todo setup access control

  THEATER_CLASSES  = (
    DEFAULT, COPRO, RESIDENT, VISITING, GUESTARTIST =
      'Default', 'Co-production', 'Resident Company', 'Visiting Company', 'Guest Artist')
  THEATER_STATUSES = (
    ACTIVE, INACTIVE = 'Active', 'Inactive'
  )
  LOGO_SIZES = (
    MEDIUM, THUMB = [250, 250], [125, 125]
  )
  # Markdown donation appeals may use these; each expands to a theater name.
  DONATION_APPEAL_PLACEHOLDERS = %w[theater company].freeze
  DEFAULT_DONATION_APPEAL = 'Yes! I love {{theater}}. Please add a tax-deductible contribution to this order.'.freeze
  PRODUCING_CLASSES = [DEFAULT, COPRO].freeze
  # Classes whose theater users count as resident (see User#is_resident?).
  RESIDENT_STATUS_CLASSES = [RESIDENT, COPRO, DEFAULT].freeze

  scope :active, -> { where(status: ACTIVE) }
  # Default and Co-production theaters first, then every other class; each group by name.
  scope :producing_first, lambda {
    producing = arel_table[:theater_class].in(PRODUCING_CLASSES)
    group_rank = Arel::Nodes::Case.new.when(producing).then(0).else(1)
    order(group_rank, :name)
  }

  validates :theater_class, inclusion: { :in => THEATER_CLASSES }
  validates :status,        inclusion: { :in => THEATER_STATUSES }
  validates :name, uniqueness: true
  validates :name, presence: true

  has_many :productions, inverse_of: :theater, dependent: :restrict_with_error
  has_many :special_offers, inverse_of: :theater
  has_many :flex_pass_offers, inverse_of: :theater
  has_many :orders, inverse_of: :theater

  include Taggable

  has_tags :theater_tags

  # Returns theaters whose name contains the string OR whose tags contain it.
  # Case-insensitive substring match.
  def self.search_by_name_or_tag(string)
    q = "%#{string.to_s.downcase}%"
    by_name_ids = where("LOWER(theaters.name) LIKE ?", q).pluck(:id)
    by_tag_ids  = joins(:theater_tags).where("LOWER(theater_tags.name) LIKE ?", q).distinct.pluck(:id)
    where(id: (by_name_ids + by_tag_ids).uniq)
  end

  has_and_belongs_to_many :users # , :as=>:owners

  has_one_attached :logo
  # has_attached_file :logo,
  #                  :path => ":rails_root/public/system/:attachment/:id/:style/:filename",
  #                  :url => "#{Rails.application.config.action_controller.relative_url_root}/system/:attachment/:id/:style/:filename",
  #                  :styles => {:medium => "250x250>", :small => "125x125>", :thumbnail => "125x125>"}
  # validates_attachment_content_type :logo, :content_type => ["image/jpg", "image/jpeg", "image/png", "image/gif"]
  validates :logo, blob: { content_type: :image }

  def class_display
    theater_class == 'Default' ? '' : theater_class
  end

  def to_s
    name
  end

  def self.allowed(current_user)
    if (current_user.respond_to?('is_theater_user?') && current_user.is_theater_user?)
  Theater.where(
      "status != 'Inactive' and id in (?)", current_user.theater_ids
    )
else
  Theater.where("status != 'Inactive'")
end
  end

  def producing?
    is_default? || is_copro?
  end

  def is_default?
    theater_class == DEFAULT
  end

  def is_copro?
    theater_class == COPRO
  end

  def is_resident?
    theater_class == RESIDENT
  end

  # Whether belonging to this theater makes a theater user resident: it must be
  # active and of one of the resident classes.
  def confers_resident_status?
    status == ACTIVE && RESIDENT_STATUS_CLASSES.include?(theater_class)
  end

  def inactive?
    status == 'Inactive'
  end

  def service_item_templates_new
    ServiceItemTemplate.where(name: service_item_template_list(default_service_items))
  end

  def service_item_templates_first_exchange
    ServiceItemTemplate.where(name: service_item_template_list(default_first_exchange_items))
  end

  def service_item_templates_addl_exchange
    ServiceItemTemplate.where(name: service_item_template_list(default_addl_exchange_items))
  end

  # The house this install belongs to, which every proper noun in the public
  # pages and the mail is named after. Ordered explicitly: an install is only
  # ever meant to have one Default row, but test data routinely has two, and
  # "whichever one MySQL happens to return first" is not a house name.
  def self.default_theater
    Theater.where(theater_class: Theater::DEFAULT).order(:id).first
  end

  # The appeal shown when this theater asks for a donation on its own order,
  # as markdown with its placeholders expanded.
  def donation_appeal_for(company: nil)
    expand_appeal(donation_appeal.presence || DEFAULT_DONATION_APPEAL, company)
  end

  # The default theater's appeal on a resident, visiting or guest company's
  # order. Never used for a co-production. Falls back to the default appeal.
  def secondary_donation_appeal_for(company:)
    expand_appeal(secondary_donation_appeal.presence || donation_appeal.presence || DEFAULT_DONATION_APPEAL, company)
  end

  private

  def expand_appeal(text, company)
    names = { 'theater' => name.to_s.strip, 'company' => company&.name.to_s.strip }
    DONATION_APPEAL_PLACEHOLDERS.reduce(text) { |appeal, key| appeal.gsub("{{#{key}}}", names.fetch(key)) }
  end

  def service_item_template_list(service_item_list)
    itm = service_item_list.nil? ? '' : service_item_list
    itm.split(',').map { |a| a.strip }
  end
end

class Theater
  before_save :create_my_emma_group # unless :my_emma_disabled?

  def my_emma_disabled?
    MyEmma.disabled?
  end

  def create_my_emma_group
    return if MyEmma.disabled?
      return if myemma_attendee_group.present? 

        grp = MyEmma::Group.find_by_group_name(my_emma_group_name)
        if grp.nil? && Rails.configuration.x.server_config['my_emma']['create_theater_groups']
          grp = MyEmma::Group.new
          grp.group_name = my_emma_group_name
          self.myemma_attendee_group = grp.id if grp.save
        else
          self.myemma_attendee_group = grp.id unless grp.nil?
        end
      
    
  end

  def my_emma_group_name
    "#{name} Attendee"
  end
end
