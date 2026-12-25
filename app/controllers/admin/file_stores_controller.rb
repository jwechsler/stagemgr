# A stored file (a generated report, an import or its results) is handed to
# the user it belongs to, and to nobody else.
class Admin::FileStoresController < Admin::ApplicationController
  def download
    authorize! :download, FileStore
    file_store = current_user.file_stores.find_by(id: params[:id])
    return head :not_found unless file_store&.datafile&.attached?

    authorize! :download, file_store
    blob = file_store.datafile.blob
    response.headers['Cache-Control'] = 'no-store'
    send_data blob.download, filename: blob.filename.sanitized, type: blob.content_type_for_serving,
                             disposition: 'attachment'
  end
end
