class FileStoreDecorator < ApplicationDecorator
  delegate_all

  # Define presentation-specific methods here. Helpers are accessed through
  # `helpers` (aka `h`). You can override attributes, for example:
  #
  #   def created_at
  #     helpers.content_tag :span, class: 'time' do
  #       object.created_at.strftime("%a %m/%d/%y")
  #     end
  #   end

  def datafile_url
    h.download_admin_file_store_url(object)
  end

  def datafile
    h.link_to(object.file_name, datafile_url)
  end
end
