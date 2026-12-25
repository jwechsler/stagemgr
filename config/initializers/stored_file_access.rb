# Stored files (FileStore: generated reports, imports and their results) are
# downloaded through Admin::FileStoresController, which checks who is asking.
# Active Storage's own endpoints go on serving the public images (production
# images, theater logos, images in emails) and answer "not found" for a blob
# that belongs to a stored file. Files reach the application in the form post
# of the page that attaches them; the browser-to-storage upload endpoints are
# switched off, and a file is never attached by naming one already in storage.
#
# The modules are defined here, outside the autoloaded directories, so a code
# reload in development finds the same module again and prepending it twice
# changes nothing.
module StoredFileAccess
  # Blobs::RedirectController, Blobs::ProxyController and the representation
  # controllers all look their blob up in set_blob (ActiveStorage::SetBlob),
  # before anything is generated or served.
  module BlobGuard
    private

    def set_blob
      super
      head :not_found if !performed? && FileStore.holds_blob?(@blob)
    end
  end

  # The disk service's file endpoint is addressed by a signed storage key.
  # Without a key the controller answers "not found" by itself.
  module DiskGuard
    def update
      head :not_found
    end

    private

    def decode_verified_key
      key = super
      key unless key && FileStore.holds_blob_key?(key[:key])
    end
  end

  module NoDirectUploads
    private

    def refuse_direct_upload
      head :not_found
    end
  end

  # A file is attached from an upload or from a file the application made
  # itself. Text standing in for a file is not a file.
  module UploadedFilesOnly
    private

    def find_or_build_blob
      raise ActiveSupport::MessageVerifier::InvalidSignature if attachable.is_a?(String)

      super
    end
  end

  def self.install
    [ActiveStorage::Blobs::RedirectController, ActiveStorage::Blobs::ProxyController,
     ActiveStorage::Representations::BaseController].each { |controller| controller.prepend(BlobGuard) }
    ActiveStorage::DiskController.prepend(DiskGuard)
    ActiveStorage::DirectUploadsController.include(NoDirectUploads)
    ActiveStorage::DirectUploadsController.prepend_before_action(:refuse_direct_upload)
    ActiveStorage::Attached::Changes::CreateOne.prepend(UploadedFilesOnly)
  end
end

Rails.application.config.to_prepare { StoredFileAccess.install }
